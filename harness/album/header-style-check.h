static void checkStyledHeader(SGRHeaderInfo *info, UIView *cover) {
    [info layoutIfNeeded];
    CGRect art = [cover convertRect:cover.bounds toView:info];
    UIView *play = [info valueForKey:@"play"];
    UILabel *title = [info valueForKey:@"title"];
    HARNESS_CHECK(UIContentSizeCategoryIsAccessibilityCategory(info.traitCollection.preferredContentSizeCategory));
    HARNESS_CHECK(info.bounds.size.height <= 350 && !cover.hidden && !CGRectIsEmpty(art));
    HARNESS_CHECK(CGRectContainsRect(info.bounds, art) && CGRectGetMaxY(art) < CGRectGetMinY(play.frame));
    HARNESS_CHECK(!title.hidden && !CGRectIsEmpty(title.frame) && CGRectContainsRect(info.bounds, title.frame));
    HARNESS_CHECK([title sizeThatFits:CGSizeMake(title.bounds.size.width, CGFLOAT_MAX)].height <= title.bounds.size.height);
    for (UIView *line in info.subviews) {
        if (line.hidden || ![line isKindOfClass:UILabel.class]) continue;
        HARNESS_CHECK(!CGRectIntersectsRect(art, line.frame));
        HARNESS_CHECK(CGRectGetMaxY(line.frame) <= CGRectGetMinY(play.frame) ||
                      CGRectGetMinY(line.frame) >= CGRectGetMaxY(play.frame));
    }
}
