# Morph harness

`PlayerMorph.x` runs against a mock of `MainUI_TabBarUIImpl.CompactOverlayTransition`,
the player animator in Spotify 9.1.90 and 9.2.0.

From the repository root:

    sh harness/morph/check.sh

`compact.inc` models the compact transition's setup, stored `UIViewPropertyAnimator`, start/pause,
gesture-driven fraction, finish/reverse/continue, and Spotify-owned completion/cancellation. Production
`PlayerMorph.x` runs against real UIKit on an isolated iOS 26.5 iPhone simulator. No phone is used.

The default-off Music preference runs in separate on/off processes. Both use a rounded sheet and
flying cover on drag; the preference stages the side insets on tap only. The harness compares
Spotify's player/bar opacities to an unhooked setup at the same accepted scroll fractions.
It samples the rendered grabber against the moving sheet and artwork during a drag and reversal,
checks for a second, offset thumbnail and an obscured title at landing,
records UIKit's continuation arguments, and hit-tests the player
or mini at completion. Cases include 99% and 100% release, same-turn reverse, re-grab and either
second decision, and stopping without finishing with the transition owner still alive.

Both interactive and automatic opens keep the bar-to-player morph. An interactive opening follower
is interrupted by a different close owner, with and without reparenting the player. Late callbacks
must leave the new close alone. An open whose player is drawn past the follower's last frame (the
render server running ahead of the display link) must carry the card's color with the player's face,
and an open whose clip takes the sleeve after it began keeps the bar's thumbnail on the card exactly
once. A cold open starts without a cover slot or field, but paints the sleeve and prepared color from
frame zero. The larger real slot arrives mid-drag without jumping, then takes the sleeve back on
completion or cancellation.
Tap-close intermediate geometry, Reduce Motion, regular width,
missing card and the native 0.30-second duration are checked separately.

An alternate owner fixture lacks the `overlayView` ivar. With the switch on it must retain the original
0.30-second duration both before and after setup, the original animator and the 1.5× follower path.

The script removes its app/builds and its own simulator, also on failure.

The player-owned cover slot uses the production Encore hook, a marked 640×573 source and a square,
letterboxed native bitmap. Its crop is checked at rest, on the first flying drag frame and after
cancellation; on tap close the flying artwork keeps the same crop.

`sh harness/morph/check.sh legacy` isolates the forced below-26 case on iOS 26.5. It links `BarTransition.x`
and Core's material with the compact UIKit animator double, tracking active links, sheet masks, live panes and
the flying CD through completion, reversal, detachment, backgrounding and the next open. Not covered:
Spotify's real player, physical iOS 16 graphics, actual gesture routing or physical 120 Hz rendering.
