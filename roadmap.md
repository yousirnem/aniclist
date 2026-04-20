Next Steps:
Debug command + logging
Parallel fetching (performance)
Binge logic (core UX)
Notifications + Waybar widget

Whole Features

1. Core Improvements

Clean and refactor codebase
Unify libraries / dependencies
Add debug command (anilist debug)
 - Enable verbose logging (console.log)
 - Add logs before critical operations (API calls, playback, state changes)

2. Playback & Watching Logic

Binge Mode
Parallel fetch of available episodes
Maintain selectable episode list
 - Remove episode from list after selection
Auto-play logic:
 - If only 1 episode → play automatically
 - If multiple → show selection again
If only one episode exists initially → start immediately
Smooth transitions (Netflix-style)
 - Skip countdown
 - Cancel via media controls
 - Fallback HUD to manually mark skip times (OP/ED/etc.)
 - Cache skip timings (future DB sync)

Watching Experience
Play opening/ending only once per session
Support complex watch order (pre-fetched list like ani-cli)
Handle partial airing (anime releasing in parts)

3. Data Fetching & Performance
Fetching Strategy
Parallelize:
 - Episode availability checks
 - Released episode search (waiting mode)
Add filters:
 - Only fetch currently airing episodes (optional)
 - Planning: filter by score
 - Exclude unreleased entries in planning/releasing
Random fetch when search is empty
Fetch recommendations in "new"

4. Notifications & Background Behavior
Notifications
Sort upcoming releases by closest time
Background mode:
 - Notify when new episode releases
 - Option: do not autoplay
Waybar widget:
 - Show next episode name + time remaining

5. State Management & AniList Sync
Sync Behavior
Update status:
 - Planning → Watching after first play
Fix rating flow after episode ends
Add re-check score option
Add review mode
Discord RPC:
 - Show mode, title, playback time

Social / Sync
Easy sync with friends:
 - Share install link
 - Sync watching progress

6. Reliability & Error Handling
Fixes
Do not exit on internal server error → retry
Do not exit if binge fetch fails
Ensure install works out-of-the-box (permissions check)

7. CLI / UX Features

CLI Enhancements
Search filters
Optional adult provider:
 - Private mode
 - Hide from main list
 - Store separately

Smart Behavior
Detect inactivity:
 - Bad rating + inactivity → mark as dropped
 - Neutral/good → mark as paused
Total daily playtime limiter
Countdown delay before autoplay

8. Planning & Discovery
Planning Features
Fetch current + upcoming seasons
Improved roadmap handling
Skip functionality in roadmap

9. UI / Experimental Features
On-screen comments (Japanese-style)
HUD for skip timing adjustments
Advanced watch order UI

10. DevOps / Repo Management
Recreate repository
Move all files into structured directories
Create symlinks if needed
Suggested Next Step (Priority Order)
Error handling fixes (stability first)
Debug command + logging
Parallel fetching (performance)
Binge logic (core UX)
Notifications + Waybar widget
AniList sync fixes
