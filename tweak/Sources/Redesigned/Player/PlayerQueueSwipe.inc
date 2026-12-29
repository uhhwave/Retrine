#pragma mark - Music queue row actions

- (BOOL)allowsQueueActionForTrack:(SPTPlayerTrack *)track group:(SGRQueueGroup *)group leading:(BOOL)leading {
    if (!track || !(group.history || group.upcoming)) return NO;
    if (_musicStyle && (_djOwned || _reordering || _returning)) return NO;
    if (!leading) return group.upcoming && !_query.length && [self canEditQueue];
    NSString *uri = SGURIString(track.URI);
    if (![uri hasPrefix:@"spotify:track:"] && !isEpisodeURI(uri)) return NO;
    if (!_musicStyle) return group.history;
    return [SGPlayerInstance() respondsToSelector:NSSelectorFromString(@"addToQueue:")];
}

- (UIAction *)queueActionForTrack:(SPTPlayerTrack *)track group:(SGRQueueGroup *)group row:(NSInteger)row leading:(BOOL)leading {
    if (![self allowsQueueActionForTrack:track group:group leading:leading]) return nil;
    NSString *(^key)(void) = leading ? nil : [self keyLaterForTrack:track group:group row:row];
    __weak typeof(self) owner = self;
    UIAction *action = [UIAction actionWithTitle:leading ? SGL(@"settings.player.queue.add", @"Add to Queue") : SGL(@"settings.player.queue.remove", @"Remove")
                                          image:[UIImage systemImageNamed:leading ? @"text.line.last.and.arrowtriangle.forward" : @"trash"]
                                     identifier:nil handler:^(UIAction *sender) {
        typeof(self) list = owner;
        [list closeSwipe];
        if (![list allowsQueueActionForTrack:track group:group leading:leading]) return;
        if (leading) [list addTrackToQueue:track];
        else [list removeKey:key()];
    }];
    if (!leading) action.attributes = UIMenuElementAttributesDestructive;
    return action;
}

- (void)forgetSwipeCell:(SGRQueueTrackCell *)cell {
    if (cell == _touchedRow) _touchedRow = nil;
    if (cell == _swipedRow) [self resetSwipe];
}

- (void)resetSwipe {
    [_swipedRow slideTo:0 animated:NO];
    _swipedRow = nil;
    _touchedRow = nil;
    _swipeAction = nil;
}

- (void)closeSwipe {
    [_swipedRow slideTo:0 animated:YES];
    _swipedRow = nil;
    _swipeAction = nil;
}

- (void)commitRowSwipe {
    UIAction *action = _swipeAction;
    [action performWithSender:nil target:nil];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)pan shouldReceiveTouch:(UITouch *)touch {
    if (_reordering) return NO;
    for (UIView *view = touch.view; view && view != pan.view; view = view.superview) {
        if (queueGrip(view) || [view isKindOfClass:UIButton.class]) return NO;
        if ([view isKindOfClass:SGRQueueTrackCell.class]) {
            _touchedRow = (SGRQueueTrackCell *)view;
            _swipeOrigin = [touch locationInView:pan.view];
            return YES;
        }
    }
    return NO;
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer {
    UIPanGestureRecognizer *pan = (UIPanGestureRecognizer *)recognizer;
    // UIKit subtracts touch slop from translation, leaving zero at the recognition boundary.
    CGPoint point = [pan locationInView:pan.view];
    CGFloat dx = point.x - _swipeOrigin.x;
    // Even an unavailable action must cancel the table's pending row selection.
    return !_reordering && fabs(dx) > fabs(point.y - _swipeOrigin.y) && _touchedRow && [self.tableView indexPathForCell:_touchedRow] != nil;
}

- (void)swipeRow:(UIPanGestureRecognizer *)pan {
    CGFloat dx = [pan locationInView:pan.view].x - _swipeOrigin.x;
    if (pan.state == UIGestureRecognizerStateBegan) {
        SGRQueueTrackCell *cell = _touchedRow;
        if (!cell) return;
        if (_swipedRow != cell) {
            [self closeSwipe];
            NSIndexPath *path = [self.tableView indexPathForCell:cell];
            if (!path) return;
            BOOL rtl = cell.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
            BOOL right = dx > 0;
            _swipeAction = [self queueActionForTrack:[self trackAt:path] group:[self groupAt:path.section] row:path.row leading:right != rtl];
            if (!_swipeAction) return;
            _swipedRow = cell;
            [cell slideTo:0 animated:NO];
            [cell showPill:_swipeAction owner:self sign:right ? 1 : -1];
            _startOffset = 0;
        } else {
            _startOffset = cell.revealOffset;
        }
        _commitSwipe = NO;
    }
    SGRQueueTrackCell *row = _swipedRow;
    if (!row) return;
    CGFloat reveal = row.revealOffset;
    CGFloat distance = MAX(0, (_startOffset + dx) * (reveal > 0 ? 1 : -1));
    BOOL commit = distance >= CGRectGetWidth(row.bounds) * 0.62;
    if (commit && !_commitSwipe) SGPlayFeedback(SGFeedbackDetent);
    _commitSwipe = commit;
    if (pan.state == UIGestureRecognizerStateEnded) {
        if (commit) [self commitRowSwipe];
        else if (distance >= fabs(reveal) / 2) [row slideTo:reveal animated:YES];
        else [self closeSwipe];
    } else if (pan.state == UIGestureRecognizerStateCancelled || pan.state == UIGestureRecognizerStateFailed) {
        [self closeSwipe];
    } else {
        [row positionSwipe:distance * (reveal > 0 ? 1 : -1)];
    }
}
