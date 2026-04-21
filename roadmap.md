# Roadmap

This is a chronological, step-by-step list of planned features and improvements, ordered from simplest to most complex.

- [x] Add `anilist config` entry point to set options
- [x] Update AniList status from "Planning" to "Watching" after the first episode is watched
- [x] Add option to filter planning list by score
- [x] Add option to only fetch currently airing episodes (when not binging)
- [x] Add search filters to the CLI
- [x] Start immediately if only one episode exists initially (Binge Mode)
- [x] Maintain a selectable episode list in Binge Mode
- [x] Add auto-play next chapter option in Binge Mode
- [x] Remove episode from list after selection in Binge Mode
- [x] Show selection again if multiple anime are in the binge list
- [x] Add re-check score option
- [x] Add review mode
- [x] Parallelize episode availability checks
- [x] Parallelize released episode search
- [x] Parallel fetch of available episodes (Binge Mode)
- [x] Sort upcoming releases by closest time
- [ ] Fetch recommendations in "new" command
- [ ] Fetch current season to allow starting to watch and upcoming seasons to allow for planing 
- [ ] Allow an entry to allow changing the status from the anime to paused or dropped, and viceversa. fetch the pause/drop anime to watching again
- [ ] Measure the time spent per day and allow a limiter
- [ ] Add Discord RPC support (title, playback time, sync status)
- [ ] Netflix-style transitions: Preload next chapter and play next chapter countdown
- [ ] Implement countdown delay before autoplay
- [ ] Netflix-style transitions: Skip countdown (intro/ending) using cached timings
- [ ] Netflix-style transitions: Option to cancel via media controls
- [ ] Netflix-style transitions: Fallback to manual skip time marking and DB upload
- [ ] Play opening/ending only once per session
- [ ] Add HUD for skip timing adjustments
- [ ] Support complex watch order (pre-fetched list like ani-cli)
- [ ] Add on-screen comments (Japanese-style)
