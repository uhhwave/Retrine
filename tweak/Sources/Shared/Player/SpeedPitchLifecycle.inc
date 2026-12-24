static void checkSilence(void) {
    pthread_mutex_lock(&sg_outputsLock);
    if (atomic_load(&multipleRunningOutputs)) reselect(NO, [NSString stringWithFormat:@"its output silent for %.0f s while another has sound", kSilentFor]);
    pthread_mutex_unlock(&sg_outputsLock);
}

static void formatChanged(void *refCon, AudioUnit unit, AudioUnitPropertyID property, AudioUnitScope scope, AudioUnitElement element) {
    if (property != kAudioUnitProperty_StreamFormat || element != 0) return;
    if (scope != kAudioUnitScope_Input && scope != kAudioUnitScope_Output) return;
    // Off the thread setting it: settling may set the unit's connection, which is not done from inside its own listener.
    Output *output = refCon;
    if (atomic_load(&output->unit) != unit) return;
    invalidateFormat(output, unit, 0);
    if (output == music()) SGPlayerInvalidateSource();
    dispatch_async(sg_outputsQueue, ^{
        pthread_mutex_lock(&sg_outputsLock);
        AudioUnit current = atomic_load(&output->unit);
        if (current && (current == unit || !verifiedFormat(output))) {
            AudioStreamBasicDescription client, hardware;
            BOOL changed;
            settle(output, &client, &hardware, &changed, NULL);
            SGLog(@"audio: output %p's format changed: Spotify's side %@, the hardware's %@", unit, formatText(&client), formatText(&hardware));
            if (changed) reselect(output == music(), nil);
            else if (output == music()) applyToFormat();
        }
        pthread_mutex_unlock(&sg_outputsLock);
    });
}

#pragma mark - Spotify's audio thread

// A format or slice Spotify sets on a mixer feeding an output: settled again, the output's own listener
// covering its side.
static void sourceChanged(AudioUnit unit, Output *settled) {
    pthread_mutex_lock(&sg_outputsLock);
    for (int i = 0; i < kMaxOutputs; i++) {
        Output *output = &sg_outputs[i];
        AudioUnit outputUnit = atomic_load(&output->unit);
        if (!outputUnit || output == settled || atomic_load(&output->source) != unit) continue;
        if (output == music()) SGPlayerInvalidateSource();
        dispatch_async(sg_outputsQueue, ^{
            pthread_mutex_lock(&sg_outputsLock);
            AudioStreamBasicDescription client, hardware;
            if (atomic_load(&output->unit) == outputUnit && atomic_load(&output->source) == unit) {
                BOOL changed;
                settle(output, &client, &hardware, &changed, NULL);
                if (changed && output == music()) reselect(YES, nil);
                else if (output == music()) applyToFormat();
            }
            pthread_mutex_unlock(&sg_outputsLock);
        });
    }
    pthread_mutex_unlock(&sg_outputsLock);
}

static BOOL alreadySet(AudioUnit unit, AudioUnitScope scope, AudioUnitElement element, const void *data, UInt32 size) {
    if (!data || size != sizeof(AudioStreamBasicDescription)) return NO;
    AudioStreamBasicDescription a, b;
    memcpy(&b, data, sizeof b);
    if (AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, scope, element, &a, &size)) return NO;
    return a.mSampleRate == b.mSampleRate && a.mFormatID == b.mFormatID && a.mFormatFlags == b.mFormatFlags &&
        a.mBytesPerPacket == b.mBytesPerPacket && a.mFramesPerPacket == b.mFramesPerPacket &&
        a.mBytesPerFrame == b.mBytesPerFrame && a.mChannelsPerFrame == b.mChannelsPerFrame && a.mBitsPerChannel == b.mBitsPerChannel;
}

static OSStatus setProperty(AudioUnit unit, AudioUnitPropertyID property, AudioUnitScope scope, AudioUnitElement element,
                            const void *data, UInt32 size) {
    if (property == kAudioUnitProperty_MakeConnection && onRenderThread()) return kAudioUnitErr_CannotDoInCurrentContext;
    if (property != kAudioUnitProperty_MakeConnection || scope != kAudioUnitScope_Input || element != 0 || !data
        || size < sizeof(AudioUnitConnection) || !isRemoteIO(unit)) {
        // Invalidate before applying a format change: Core Audio's listener may arrive later. Even
        // setting the same format conservatively invalidates a prepared source's negotiated contract.
        Output *settled = NULL;
        BOOL format = property == kAudioUnitProperty_StreamFormat;
        if (format) {
            pthread_mutex_lock(&sg_outputsLock);
            Output *current = music();
            if (current && (unit == atomic_load(&current->unit) || unit == atomic_load(&current->source))) {
                SGPlayerInvalidateSource();
                if (!alreadySet(unit, scope, element, data, size)) invalidateFormat(current, NULL, 0);
                settled = current;
            }
        }
        OSStatus status = sg_setProperty(unit, property, scope, element, data, size);
        if (settled) {
            AudioStreamBasicDescription client, hardware;
            BOOL changed;
            settle(settled, &client, &hardware, &changed, NULL);
            if (changed) reselect(YES, nil);
            else applyToFormat();
        }
        if (format) pthread_mutex_unlock(&sg_outputsLock);
        if (status == noErr && (format || property == kAudioUnitProperty_MaximumFramesPerSlice)) sourceChanged(unit, settled);
        return status;
    }
    const AudioUnitConnection *connection = data;
    pthread_mutex_lock(&sg_outputsLock);
    if (changingOutputs || disposalPending(unit) || disposalPending(connection->sourceAudioUnit)) {
        pthread_mutex_unlock(&sg_outputsLock);
        return kAudioUnitErr_CannotDoInCurrentContext;
    }
    Output *existing = outputOf(unit);
    Output *output = existing ?: outputFor(unit);
    if (!output) {
        pthread_mutex_unlock(&sg_outputsLock);
        return sg_setProperty(unit, property, scope, element, data, size);
    }
    BOOL reserved = beginRouteChange(1u << (output - sg_outputs));
    if (!reserved || disposalPending(unit) || disposalPending(connection->sourceAudioUnit)) {
        if (!existing) atomic_store(&output->unit, NULL);
        if (reserved) endRouteChange();
        pthread_mutex_unlock(&sg_outputsLock);
        return kAudioUnitErr_CannotDoInCurrentContext;
    }
    SGPlayerInvalidateSource();
    if (!connection->sourceAudioUnit) {
        if (output == music()) invalidateDSPLocked();
        BOOL wasTaken = atomic_exchange(&output->taken, false);
        atomic_store(&output->source, NULL);
        updateChecking();
        if (wasTaken) {
            AURenderCallbackStruct none = {0};
            sg_setProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &none, sizeof none);
        }
        SGLog(@"audio: Spotify disconnected output %p", unit);
        OSStatus status = sg_setProperty(unit, property, scope, element, data, size);
        reselect(output == music(), @"its output disconnected");
        endRouteChange();
        pthread_mutex_unlock(&sg_outputsLock);
        return status;
    }
    // A new mixer: the old one's render, if any, ends first, and the new one's time starts at 0.
    BOOL newSource = atomic_load(&output->source) != connection->sourceAudioUnit || output->sourceBus != connection->sourceOutputNumber;
    if (newSource) {
        if (output == music()) {
            discardTrim(NO);
            invalidateDSPLocked();
        }
        atomic_store(&output->stageGeneration, UINT64_MAX);
        atomic_store(&output->taken, false);
        atomic_store(&output->source, NULL);
        updateChecking();
        output->sourceBus = connection->sourceOutputNumber;
        output->sourceTime = 0;
        atomic_store(&output->source, connection->sourceAudioUnit);
        updateChecking();
    }
    markEvent(output);
    AudioStreamBasicDescription client, hardware;
    // Spotify's connection is made too only when the callback cannot stand in for it.
    BOOL formatChanged;
    OSStatus status;
    NSString *why = settle(output, &client, &hardware, &formatChanged, &status);
    SGLog(@"audio: Spotify connects mixer %p (bus %u) to output %p, %@%@", connection->sourceAudioUnit, (unsigned)connection->sourceOutputNumber,
          unit, formatText(&client), why ? [@"; its own connection kept: " stringByAppendingString:why] : @"; fed through the mod's callback");
    reselect(output == music() && (newSource || formatChanged), @"Spotify connected it last");
    endRouteChange();
    pthread_mutex_unlock(&sg_outputsLock);
    return status;
}

static OSStatus (*sg_startOutput)(AudioUnit unit);

// The silence check, a couple of times a second while two connected outputs run, as choose() only uses sound
// to break ties between connected running outputs. Under sg_outputsLock, after any running or connection change.
static void updateChecking(void) {
    static dispatch_source_t timer;   // kept for good: a source must not be released while suspended
    int contenders = 0;
    for (int i = 0; i < kMaxOutputs; i++) {
        contenders += atomic_load(&sg_outputs[i].unit)
            && atomic_load(&sg_outputs[i].running)
            && atomic_load(&sg_outputs[i].source);
    }
    BOOL checking = contenders > 1;
    if (atomic_exchange(&multipleRunningOutputs, checking) == checking) return;
    setWorkBit(kWorkMetering, checking);
    if (!timer) {
        timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, sg_outputsQueue);
        dispatch_source_set_event_handler(timer, ^{
            checkSilence();
        });
    }
    if (!checking) {
        dispatch_suspend(timer);
        return;
    }
    uint64_t every = (uint64_t)(kCheckEvery * NSEC_PER_SEC);
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)every), every, NSEC_PER_SEC / 10);
    dispatch_resume(timer);
}

static BOOL publishRunning(Output *output) {
    bool running = output->baseRunning;
    for (SGRunCall *p = output->pending; !running && p; p = p->next) running = p->isStart;
    if (atomic_exchange(&output->running, running) == running) return NO;
    updateChecking();
    return YES;
}

static void checkOutputRunning(Output *output, AudioUnit unit, uint64_t unitGen) {
    pthread_mutex_lock(&sg_outputsLock);
    if (!sg_observesDisposal || atomic_load(&output->unit) != unit || atomic_load(&output->unitGeneration) != unitGen) {
        pthread_mutex_unlock(&sg_outputsLock);
        return;
    }
    if (output->pending) {
        output->runningCheckDeferred = YES;
        pthread_mutex_unlock(&sg_outputsLock);
        return;
    }
    UInt32 live = 0, size = sizeof live;
    OSStatus status = AudioUnitGetProperty(unit, kAudioOutputUnitProperty_IsRunning, kAudioUnitScope_Global, 0, &live, &size);
    if (status != noErr || size != sizeof live) {
        pthread_mutex_unlock(&sg_outputsLock);
        return;
    }
    bool isRunning = live != 0;
    if (output->baseRunning != isRunning) {
        output->baseRunning = isRunning;
        if (isRunning) {
            markEvent(output);
            atomic_store(&output->sleepStarting, true);
            bumpControlGen();
        }
        if (publishRunning(output)) {
            reselect(music() == output, isRunning ? @"its output resumed" : @"its output is no longer running");
            if (!isRunning)
                SGLog(@"audio: output %p is no longer running (Spotify's side %.0f Hz); the processors are on %@",
                      unit, rateOf(&output->client), describe(music()));
        }
    }
    pthread_mutex_unlock(&sg_outputsLock);
}

static void runningChanged(void *refCon, AudioUnit unit, AudioUnitPropertyID property, AudioUnitScope scope, AudioUnitElement element) {
    if (property != kAudioOutputUnitProperty_IsRunning || scope != kAudioUnitScope_Global || element != 0) return;
    Output *output = refCon;
    if (atomic_load(&output->unit) != unit) return;
    uint64_t unitGen = atomic_load(&output->unitGeneration);
    dispatch_async(sg_outputsQueue, ^{
        checkOutputRunning(output, unit, unitGen);
    });
}

static void admitRun(Output *output, SGRunCall *call) {
    call->next = output->pending;
    output->pending = call;
    if (call->isStart) {
        call->priorEvent = output->event;
        publishRunning(output);
    }
}

static void finishRun(Output *output, SGRunCall *call, OSStatus status) {
    pthread_mutex_lock(&sg_outputsLock);
    SGRunCall **link = &output->pending;
    OutputEvent *event = &output->event;
    while (*link && *link != call) {
        // A newer start holds the prior event that would become visible if it failed.
        if ((*link)->isStart) event = &(*link)->priorEvent;
        link = &(*link)->next;
    }
    if (*link) {
        uint64_t order = output->event.order;
        SGRunCall *keep = status == noErr ? NULL : call->next;
        if (status == noErr) output->baseRunning = call->isStart;
        // Failed starts and starts superseded by a stop lose their marks, not later connections or handoffs.
        if (status != noErr || !call->isStart) {
            for (SGRunCall *p = call; p != keep; p = p->next) {
                if (p->isStart && event->order == p->markedOrder) *event = p->priorEvent;
            }
        }
        *link = keep;
        if (publishRunning(output) || output->event.order != order) {
            reselect(music() == output, call->isStart ? @"its starts settled" : @"its output stopped");
            if (!call->isStart && status == noErr)
                SGLog(@"audio: output %p stopped (Spotify's side %.0f Hz); the processors are on %@", atomic_load(&output->unit), rateOf(&output->client), describe(music()));
        }
    }
    AudioUnit deferredUnit = NULL;
    uint64_t deferredGen = 0;
    if (!output->pending && output->runningCheckDeferred) {
        output->runningCheckDeferred = NO;
        deferredUnit = atomic_load(&output->unit);
        deferredGen = atomic_load(&output->unitGeneration);
    }
    pthread_mutex_unlock(&sg_outputsLock);
    if (deferredUnit) {
        dispatch_async(sg_outputsQueue, ^{
            checkOutputRunning(output, deferredUnit, deferredGen);
        });
    }
}

static OSStatus startOutput(AudioUnit unit) {
    if (!isRemoteIO(unit)) return sg_startOutput(unit);
    pthread_mutex_lock(&sg_outputsLock);
    if (disposalPending(unit)) {
        pthread_mutex_unlock(&sg_outputsLock);
        return kAudioUnitErr_CannotDoInCurrentContext;
    }
    Output *output = outputFor(unit);
    SGRunCall call = {.isStart = true};
    if (output) {
        admitRun(output, &call);
        AudioStreamBasicDescription client, hardware;
        NSString *why = settle(output, &client, &hardware, NULL, NULL);
        markEvent(output);
        atomic_store(&output->sleepStarting, true);
        bumpControlGen();
        output->notifyAttempted = YES;
        if (!output->notified) output->notified = AudioUnitAddRenderNotify(unit, rendered, output) == noErr;
        if (!output->listened)
            output->listened = AudioUnitAddPropertyListener(unit, kAudioUnitProperty_StreamFormat, formatChanged, output) == noErr;
        if (sg_observesDisposal && !output->runningListened)
            output->runningListened = AudioUnitAddPropertyListener(unit, kAudioOutputUnitProperty_IsRunning, runningChanged, output) == noErr;
        // Every start of the music's output is told, so what holds sound from before the pause starts over.
        reselect(music() == output, @"Spotify started it last");
        call.markedOrder = output->event.order;
        AudioUnit source = atomic_load(&output->source);
        SGLog(@"audio: output %p started: Spotify's side %@, the hardware's %@, %@; the processors are on %@", unit, formatText(&client),
              formatText(&hardware), !source ? @"fed by Spotify itself" : why ? [NSString stringWithFormat:@"mixer %p through Spotify's connection (%@)", source, why]
              : [NSString stringWithFormat:@"mixer %p through the mod's callback", source], music() == output ? @"this one" : describe(music()));
    }
    pthread_mutex_unlock(&sg_outputsLock);
    OSStatus status = sg_startOutput(unit);
    if (output) finishRun(output, &call, status);
    return status;
}

static OSStatus (*sg_stopOutput)(AudioUnit unit);

static OSStatus stopOutput(AudioUnit unit) {
    pthread_mutex_lock(&sg_outputsLock);
    Output *output = outputOf(unit);
    SGRunCall call = {.isStart = false};
    if (output) {
        admitRun(output, &call);
        if (output == music()) SGPlayerInvalidateSource();
    }
    pthread_mutex_unlock(&sg_outputsLock);
    OSStatus status = sg_stopOutput(unit);
    if (output) finishRun(output, &call, status);
    return status;
}

static OSStatus (*sg_dispose)(AudioComponentInstance unit);

static unsigned disposalSlots(AudioUnit unit) {
    unsigned slots = 0;
    for (int i = 0; unit && i < kMaxOutputs; ++i) {
        AudioUnit outputUnit = atomic_load(&sg_outputs[i].unit);
        if (outputUnit && (outputUnit == unit || atomic_load(&sg_outputs[i].source) == unit)) slots |= 1u << i;
    }
    return slots;
}

// The signal is created before installing the hooks. Publishing the request
// also closes render admission for every output sharing this unit.
static OSStatus deferDisposal(AudioUnit unit) {
    if (disposalPending(unit)) return noErr;
    atomic_fetch_add(&sg_disposalCount, 1);
    for (int i = 0; i < kDisposalCapacity; ++i) {
        AudioUnit empty = NULL;
        if (atomic_compare_exchange_strong(&sg_disposals[i], &empty, unit)) {
            dispatch_source_merge_data((__bridge dispatch_source_t)sg_disposalSignal, 1);
            return noErr;
        }
        if (empty == unit) {
            atomic_fetch_sub(&sg_disposalCount, 1);
            return noErr;
        }
    }
    atomic_fetch_sub(&sg_disposalCount, 1);
    return kAudioUnitErr_CannotDoInCurrentContext;
}

static OSStatus disposeReserved(AudioUnit unit, unsigned slots) {
    SGPlayerInvalidateSource();
    BOOL selected = NO;
    Output *device = NULL;
    for (int i = 0; i < kMaxOutputs; i++) {
        if (!(slots & (1u << i))) continue;
        Output *output = &sg_outputs[i];
        AudioUnit outputUnit = atomic_load(&output->unit);
        if (output == music()) { invalidateDSPLocked(); selected = YES; }
        atomic_store(&output->source, NULL);
        if (outputUnit == unit) {
            device = output;
            output->pending = NULL;
            output->runningCheckDeferred = NO;
            output->baseRunning = false;
            publishRunning(output);
            atomic_fetch_add(&output->unitGeneration, 1);
            if (output != music()) {
                os_unfair_lock_lock(&sg_clockLock);
                discardPendingNativeLocked(output);
                os_unfair_lock_unlock(&sg_clockLock);
            }
        }
    }
    if (slots) {
        updateChecking();
        reselect(selected, @"a unit disposed");
    }
    OSStatus status = sg_dispose(unit);
    if (status == noErr) {
        if (device) atomic_store(&device->unit, NULL);
    } else SGLog(@"audio: disposal of %p failed (%d)", unit, (int)status);
    if (slots) endRouteChange();
    return status;
}

static void processDisposals(BOOL newWork) {
    // Only sg_outputsQueue touches retry state. Keep the request published
    // during backoff so another wakeup cannot dispose the same unit early.
    enum { maxAttempts = 3, firstRetryMS = 10 };
    static unsigned failures[kDisposalCapacity];
    static BOOL backingOff[kDisposalCapacity];
    enum { maxContentionMS = 32 };
    static dispatch_source_t retry;
    static unsigned contentionMS;
    BOOL blocked = NO, progress = NO;
    pthread_mutex_lock(&sg_outputsLock);
    for (int i = 0; i < kDisposalCapacity; ++i) {
        AudioUnit unit = atomic_load(&sg_disposals[i]);
        if (!unit || backingOff[i]) continue;
        unsigned slots = disposalSlots(unit);
        if (slots && !tryRouteChange(slots)) {
            blocked = YES;
            continue;
        }
        progress = YES;
        if (disposeReserved(unit, slots) != noErr && ++failures[i] < maxAttempts) {
            backingOff[i] = YES;
            int64_t delay = (firstRetryMS * NSEC_PER_MSEC) << (failures[i] - 1);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay), sg_outputsQueue, ^{
                backingOff[i] = NO;
                processDisposals(NO);
            });
            continue;
        }
        failures[i] = 0;
        atomic_store(&sg_disposals[i], NULL);
        atomic_fetch_sub(&sg_disposalCount, 1);
    }
    pthread_mutex_unlock(&sg_outputsLock);
    if (!blocked) {
        if (contentionMS) dispatch_source_set_timer(retry, DISPATCH_TIME_FOREVER, DISPATCH_TIME_FOREVER, 0);
        contentionMS = 0;
        return;
    }
    if (!retry) {
        retry = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, sg_outputsQueue);
        dispatch_source_set_event_handler(retry, ^{ processDisposals(NO); });
        dispatch_activate(retry);
    }
    contentionMS = newWork || progress || !contentionMS ? 1 : MIN(2 * contentionMS, maxContentionMS);
    dispatch_source_set_timer(retry, dispatch_time(DISPATCH_TIME_NOW, contentionMS * NSEC_PER_MSEC), DISPATCH_TIME_FOREVER, 0);
}

static void drainDisposals(void) {
    processDisposals(YES);
}

static OSStatus disposeUnit(AudioComponentInstance unit) {
    if (disposalPending(unit)) return noErr;
    if (onRenderThread()) return unit ? deferDisposal(unit) : kAudioUnitErr_CannotDoInCurrentContext;
    pthread_mutex_lock(&sg_outputsLock);
    OSStatus status = noErr;
    if (!disposalPending(unit)) {
        unsigned slots = disposalSlots(unit);
        if (changingOutputs || (slots && !beginRouteChange(slots))) status = deferDisposal(unit);
        else if (slots && disposalPending(unit)) endRouteChange();
        else status = disposeReserved(unit, slots);
    }
    pthread_mutex_unlock(&sg_outputsLock);
    return status;
}
