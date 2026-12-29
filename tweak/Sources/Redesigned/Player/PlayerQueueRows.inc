- (SGRQueueGroup *)groupAt:(NSInteger)section {
    return section >= 0 && section < (NSInteger)_groups.count ? _groups[(NSUInteger)section] : nil;
}

- (SPTPlayerTrack *)trackAt:(NSIndexPath *)path {
    NSArray<SPTPlayerTrack *> *tracks = [self groupAt:path.section].tracks;
    return path.row >= 0 && path.row < (NSInteger)tracks.count ? tracks[(NSUInteger)path.row] : nil;
}

#pragma mark - the list

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return (NSInteger)_groups.count; }

// The Music app's heading for `group`, the blend under the first heading of the songs to come.
- (void)configureHeading:(SGRQueueMusicHeader *)header section:(NSInteger)section {
    SGRQueueGroup *group = [self groupAt:section];
    header.title.text = group.title;
    header.subtitle.text = group.subtitle;
    [header.blend setText:(NSUInteger)section == [self firstUpcomingSection] ? _blendText : nil];
    header.isAccessibilityElement = NO;
    header.title.accessibilityTraits = UIAccessibilityTraitHeader;
    __weak typeof(self) weakSelf = self;
    if (group.autoplay && _autoplay != SGAutoplayUnavailable) {
        [header setActionTitle:nil];
        header.onAction = nil;
        [header setAutoplaySwitchShown:YES on:_autoplay == SGAutoplayOn];
        header.onAutoplay = ^(BOOL on) { [weakSelf setAutoplay:on]; };
    } else {
        [header setAutoplaySwitchShown:NO on:NO];
        header.onAutoplay = nil;
        __weak UIButton *button = header.action;
        if (group.history && group.tracks.count) {
            [header setActionTitle:SGL(@"settings.player.queue.clear", @"Clear")];
            header.onAction = ^{ [weakSelf confirmClearHistoryFrom:button]; };
        } else if (group.queued && group.tracks.count && !_displayedDJ && queueEditable(_snapshot, _reportPlayer)) {
            [header setActionTitle:SGL(@"settings.player.queue.clear_queue", @"Clear queue")];
            header.onAction = ^{ [weakSelf confirmClearQueueFrom:button]; };
        } else {
            [header setActionTitle:nil];
            header.onAction = nil;
        }
    }
    [header setNeedsLayout];
}

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    SGRQueueGroup *group = [self groupAt:section];
    if (_musicStyle && group.controls) {
        // Only the room: the page draws the toggles over the list where this stands, held at the top once the list has
        // carried them there.
        UITableViewHeaderFooterView *head = [table dequeueReusableHeaderFooterViewWithIdentifier:@"controls"];
        head.backgroundConfiguration = [UIBackgroundConfiguration clearConfiguration];
        return head;
    }
    if (_musicStyle) {
        if (!group.tracks.count && !(group.autoplay && _autoplay != SGAutoplayUnavailable)) return nil;
        SGRQueueMusicHeader *header = [table dequeueReusableHeaderFooterViewWithIdentifier:@"heading"];
        [self configureHeading:header section:section];
        if (group.autoplay && _autoplay != SGAutoplayUnavailable) _autoplaySwitch = header.autoplaySwitch.control;
        return header;
    }
    return group.upNext && group.tracks.count ? _upNext : nil;
}

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section {
    SGRQueueGroup *group = [self groupAt:section];
    if (_musicStyle && group.controls) return self.headHeight + kMusicControlsHeight + kMusicControlsBelow;
    if (_musicStyle) {
        if (!group.tracks.count && !(group.autoplay && _autoplay != SGAutoplayUnavailable)) return CGFLOAT_MIN;
        static SGRQueueMusicHeader *measure;
        if (!measure) measure = [[SGRQueueMusicHeader alloc] initWithReuseIdentifier:nil];
        [self configureHeading:measure section:section];
        return [measure heightForWidth:table.bounds.size.width];
    }
    return group.upNext && group.tracks.count ? [self upNextHeight] : UITableViewAutomaticDimension;
}

// The Music app's History ends clear of the playing song's thumbnail and title under it: 25 pt from the last cover's
// bottom to the thumbnail's top, measured on its player (iOS 26, 2026-11-26). The row's own kMusicRowPad under the cover is part of that.
static const CGFloat kMusicHistoryGap = 25;

- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section {
    SGRQueueGroup *group = [self groupAt:section];
    if (_musicStyle && group.history && group.tracks.count) return kMusicHistoryGap - kMusicRowPad;
    return table.sectionFooterHeight;
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
    SGRQueueGroup *group = [self groupAt:section];
    return _musicStyle || group.upNext ? nil : group.title;
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[self groupAt:section].tracks.count;
}

- (void)configureText:(UIListContentConfiguration *)content cell:(UITableViewCell *)cell track:(SPTPlayerTrack *)track shown:(SGRExplicitBadgeStyle)shown {
    NSString *title = [self titleForTrack:track], *artist = [self artistForTrack:track];
    content.secondaryText = artist;
    [self setTitleIn:content cell:cell track:track shown:shown];
    cell.contentConfiguration = content;
    cell.accessibilityLabel = artist.length ? [NSString stringWithFormat:@"%@, %@", title, artist] : title;
}

- (void)refreshTextIn:(UITableViewCell *)cell track:(SPTPlayerTrack *)track {
    UIListContentConfiguration *content = (id)cell.contentConfiguration;
    if (![content isKindOfClass:UIListContentConfiguration.class]) return;
    SGRExplicitBadgeStyle shown = shownBadge(track);
    NSString *title = [self titleForTrack:track], *artist = [self artistForTrack:track];
    if ([objc_getAssociatedObject(cell, &kCellBadgeKey) isEqual:@(shown)] &&
        (track.trackTitle.length || content.text == title || [content.text isEqual:title]) &&
        (content.secondaryText == artist || [content.secondaryText isEqual:artist])) return;
    [self configureText:content cell:cell track:track shown:shown];
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"track"]
        ?: [[SGRQueueTrackCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"track"];
    clearCut(cell);
    cell.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    SPTPlayerTrack *track = [self trackAt:path];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.textProperties.color = self.embedded ? SGRPrimary() : UIColor.whiteColor;
    content.textProperties.font = SGCategoryCappedFont(UIFontTextStyleBody, UIFontWeightRegular, UIContentSizeCategoryAccessibilityMedium);
    content.textProperties.numberOfLines = 1;
    content.secondaryTextProperties.color = self.embedded ? SGRSecondary() : SGRStockSecondary();
    content.secondaryTextProperties.font = SGCategoryCappedFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryAccessibilityMedium);
    content.secondaryTextProperties.numberOfLines = 1;
    content.imageProperties.reservedLayoutSize = CGSizeMake(kCoverSide, kCoverSide);
    content.imageProperties.maximumSize = CGSizeMake(kCoverSide, kCoverSide);
    content.imageProperties.cornerRadius = SGRRadiusThumb;
    if (_musicStyle) {
        // Rows on the player's own background at its margin, as the Music app lays its queue out.
        cell.backgroundColor = UIColor.clearColor;
        // Pressed, the Music app's row takes white at 0.05.
        UIView *pressed = [UIView new];
        pressed.backgroundColor = [UIColor colorWithWhite:1 alpha:SGRIncreaseContrast() ? 0.16 : 0.05];
        cell.selectedBackgroundView = pressed;
        content.imageProperties.reservedLayoutSize = CGSizeMake(kMusicCoverSide, kMusicCoverSide);
        content.imageProperties.maximumSize = CGSizeMake(kMusicCoverSide, kMusicCoverSide);
        content.imageProperties.cornerRadius = kMusicCoverRadius;
        content.imageToTextPadding = kMusicCoverGap;
        // The Music app's titles stand 2 pt apart (its cell's stack spacing, scaled with the text size).
        content.textToSecondaryTextVerticalPadding = [UIFontMetrics.defaultMetrics scaledValueForValue:2 compatibleWithTraitCollection:cell.traitCollection];
        content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(kMusicRowPad, SGRPlayerSideMargin, kMusicRowPad, SGRPlayerSideMargin);
        // Its cell's title is Body and the artist under it Footnote, in the secondary label color, both with tight leading.
        content.textProperties.font = tightFont(UIFontTextStyleBody);
        content.secondaryTextProperties.font = tightFont(UIFontTextStyleFootnote);
        // The grip stands at the player's margin, under the toggles' trailing edge, as the Music app's does, rather
        // than at the table's own margin nearer the edge.
        cell.preservesSuperviewLayoutMargins = NO;
        cell.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(0, SGRPlayerSideMargin, 0, SGRPlayerSideMargin);
    }
    if (SGCurrentVisualMode()) content.imageProperties.cornerRadius = SGRModeCoverRadius(_musicStyle ? kMusicCoverSide : kCoverSide);
    cell.showsReorderControl = _musicStyle && !_query.length;
    [self configureText:content cell:cell track:track shown:shownBadge(track)];
    [self repaintCell:cell atPath:path];
    cell.isAccessibilityElement = YES;
    SGRQueueGroup *group = [self groupAt:path.section];
    BOOL playable = group.upcoming || ([self canReplay:group] && [self replayable:track back:NULL]);
    cell.accessibilityTraits = playable ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    cell.selectionStyle = playable ? UITableViewCellSelectionStyleDefault : UITableViewCellSelectionStyleNone;
    __weak typeof(self) weakSelf = self;
    __weak UITableViewCell *weakCell = cell;
    ((SGRQueueTrackCell *)cell).accessibilityActionsProvider = ^NSArray<UIAccessibilityCustomAction *> *{
        typeof(self) strongSelf = weakSelf;
        UITableViewCell *strongCell = weakCell;
        NSIndexPath *currentPath = strongCell ? [strongSelf.tableView indexPathForCell:strongCell] : nil;
        if (!strongSelf || !currentPath) return nil;
        SGRQueueGroup *currentGroup = [strongSelf groupAt:currentPath.section];
        SPTPlayerTrack *currentTrack = [strongSelf trackAt:currentPath];
        if (!currentTrack || currentGroup.nowPlaying) return nil;
        NSMutableArray<UIAccessibilityCustomAction *> *actions = [NSMutableArray array];
        for (NSArray<UIAction *> *menuGroup in [strongSelf menuGroupsForTrack:currentTrack group:currentGroup row:currentPath.row sourceView:strongCell]) {
            for (UIAction *action in menuGroup) {
                [actions addObject:[[UIAccessibilityCustomAction alloc] initWithName:action.title actionHandler:^BOOL(UIAccessibilityCustomAction *custom) {
                    [action performWithSender:nil target:nil];
                    return YES;
                }]];
            }
        }
        return actions.count ? actions : nil;
    };
    return cell;
}

- (void)tableView:(UITableView *)table willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)path {
    // A row coming on screen under what is held at the top is hidden from its first frame.
    if (cell != _lifted) cutUnder(cell, table, _cut);
    // A prepared cell can return without another cellForRow: (even after its download failed).
    SPTPlayerTrack *track = [self trackAt:path];
    [self requestMetaForTrack:track];
    if (!_reordering && !_returning) [self refreshTextIn:cell track:track];
    [self repaintCell:cell atPath:path];
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)table contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)path point:(CGPoint)point {
    SGRQueueGroup *group = [self groupAt:path.section];
    SPTPlayerTrack *track = [self trackAt:path];
    if (!track || group.nowPlaying) return nil;
    UITableViewCell *cell = [table cellForRowAtIndexPath:path];
    NSArray<NSArray<UIAction *> *> *menuGroups = [self menuGroupsForTrack:track group:group row:path.row sourceView:cell ?: table];
    if (!menuGroups.count) return nil;
    NSMutableArray<UIMenu *> *menus = [NSMutableArray arrayWithCapacity:menuGroups.count];
    for (NSArray<UIAction *> *items in menuGroups) {
        [menus addObject:[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:items]];
    }
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil
                                                    actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        return [UIMenu menuWithChildren:menus];
    }];
}
