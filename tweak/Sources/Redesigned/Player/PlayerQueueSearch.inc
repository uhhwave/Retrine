static const CGFloat kQueueSearchHeight = 48;

- (void)installSearch {
    UITableView *table = self.tableView;
    table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _searchBar = [UIView new];
    _searchBar.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _search = [UISearchTextField new];
    _search.textColor = _search.tintColor = SGRPrimary();
    _search.backgroundColor = [UIColor colorWithWhite:0 alpha:0.32];
    _search.attributedPlaceholder = [[NSAttributedString alloc] initWithString:SGL(@"settings.player.queue.search", @"Search queue")
        attributes:@{NSForegroundColorAttributeName:SGRSecondary()}];
    _search.leftView.tintColor = SGRSecondary();
    _search.font = SGCategoryCappedFont(UIFontTextStyleCallout, UIFontWeightRegular, UIContentSizeCategoryExtraExtraExtraLarge);
    _search.accessibilityIdentifier = @"retrine.queue.search";
    _search.clearButtonMode = UITextFieldViewModeAlways;
    _search.returnKeyType = UIReturnKeyDone;
    _search.autocorrectionType = UITextAutocorrectionTypeNo;
    [_search addTarget:self action:@selector(searchChanged) forControlEvents:UIControlEventEditingChanged];
    [_search addTarget:_search action:@selector(resignFirstResponder) forControlEvents:UIControlEventEditingDidEndOnExit];
    _jump = [UIButton buttonWithType:UIButtonTypeSystem];
    [_jump setImage:[UIImage systemImageNamed:@"scope"] forState:UIControlStateNormal];
    _jump.accessibilityIdentifier = @"retrine.queue.jump";
    _jump.accessibilityLabel = SGL(@"settings.player.queue.jump", @"Jump to Now Playing");
    _jump.tintColor = SGRPrimary();
    [_jump addTarget:self action:@selector(jumpToCurrent) forControlEvents:UIControlEventTouchUpInside];
    [_searchBar addSubview:_search];
    [_searchBar addSubview:_jump];
    if (!_musicStyle) {
        UIVisualEffectView *material = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
        material.frame = _searchBar.bounds;
        material.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [_searchBar insertSubview:material atIndex:0];
        [table addSubview:_searchBar];
        _searchBar.layer.zPosition = 100;
        table.contentInset = UIEdgeInsetsMake(kQueueSearchHeight, 0, 0, 0);
        table.verticalScrollIndicatorInsets = table.contentInset;
    }
}

- (void)filterGroups {
    NSMutableArray *matches = [NSMutableArray array];
    NSUInteger start = 0;
    NSStringCompareOptions options = NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch;
    for (SGRQueueGroup *group in _groups) {
        NSMutableArray *positions = [NSMutableArray array];
        NSIndexSet *indices = [group.tracks indexesOfObjectsPassingTest:^BOOL(SPTPlayerTrack *track, NSUInteger i, BOOL *stop) {
            if ([track.trackTitle rangeOfString:self->_query options:options].location == NSNotFound &&
                [(track.artistName ?: @"") rangeOfString:self->_query options:options].location == NSNotFound) return NO;
            if (group.upcoming) [positions addObject:@(start + i)];
            return YES;
        }];
        if (group.upcoming) start += group.tracks.count;
        if (!indices.count && !group.controls) continue;
        group.tracks = [group.tracks objectsAtIndexes:indices];
        group.positions = positions;
        [matches addObject:group];
    }
    _groups = matches;
}

- (void)searchChanged {
    NSString *query = [(_search.text ?: @"") stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (_reordering || [query isEqualToString:_query ?: @""]) return;
    [self endReturning];
    _query = query;
    [self presentGroupsRestoring:nil];
    if (!_query.length) [self jumpToCurrent];
    else {
        [self restoreOffsetY:[self leastOffset]];
        [self reportScroll];
    }
}

- (NSIndexPath *)nowPlayingPath {
    if (!_current || _query.length) return nil;
    return [NSIndexPath indexPathForRow:0 inSection:_showsHistory ? 1 : 0];
}

- (void)jumpToCurrent {
    [_search resignFirstResponder];
    if (_query.length) {
        _search.text = @"";
        [self searchChanged];
        return;
    }
    if (_musicStyle) {
        [self endReturning];
        [self.tableView layoutIfNeeded];
        [self.tableView setContentOffset:CGPointMake(0, [self restOffset]) animated:NO];
    }
    else {
        NSIndexPath *path = [self nowPlayingPath];
        if (path) [self.tableView scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
    }
    [self reportScroll];
}

- (void)placeSearch {
    UITableView *table = self.tableView;
    if (!_musicStyle) {
        CGFloat y = table.contentOffset.y + table.adjustedContentInset.top - kQueueSearchHeight;
        _searchBar.frame = CGRectMake(0, y, table.bounds.size.width, kQueueSearchHeight);
        if (_searchBar && table.subviews.lastObject != _searchBar) [table bringSubviewToFront:_searchBar];
    }
    BOOL away = _query.length > 0;
    if (!away && _musicStyle) away = fabs(table.contentOffset.y - [self restOffset]) > 1;
    if (!away && !_musicStyle) {
        NSIndexPath *path = [self nowPlayingPath];
        if (path && path.section < table.numberOfSections && [table numberOfRowsInSection:path.section]) {
            CGRect visible = UIEdgeInsetsInsetRect(table.bounds, table.adjustedContentInset);
            CGRect row = [table rectForRowAtIndexPath:path];
            away = CGRectGetMinY(row) < CGRectGetMinY(visible) || CGRectGetMaxY(row) > CGRectGetMaxY(visible);
        }
    }
    _jump.hidden = !away || _reordering;
    CGFloat margin = _musicStyle ? SGRPlayerSideMargin : table.layoutMargins.left;
    CGFloat width = MAX(0, _searchBar.bounds.size.width - 2 * margin);
    CGFloat button = _jump.hidden ? 0 : kQueueSearchHeight;
    BOOL rtl = _searchBar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
    _search.frame = CGRectMake(margin + (rtl ? button : 0), (kQueueSearchHeight - kMusicControlsHeight) / 2,
                               MAX(0, width - button), kMusicControlsHeight);
    _jump.frame = CGRectMake(rtl ? margin : margin + width - button, 0, button, kQueueSearchHeight);
}
