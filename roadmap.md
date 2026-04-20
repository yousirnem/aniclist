# Roadmap

This is a chronological, step-by-step list of planned features and improvements, ordered from simplest to most complex.

- [x] Add `anilist config` entry point to set options
- [x] Update AniList status from "Planning" to "Watching" after the first episode is watched
- [x] Add option to filter planning list by score
- [x] Add option to only fetch currently airing episodes (when not binging)
- [ ] Add search filters to the CLI
- [ ] Start immediately if only one episode exists initially (Binge Mode)
- [ ] Maintain a selectable episode list in Binge Mode
- [ ] Remove episode from list after selection in Binge Mode
- [ ] Show selection again if multiple anime are in the binge list
- [ ] Add re-check score option
- [ ] Add review mode
- [ ] Parallelize episode availability checks
- [ ] Parallelize released episode search
- [ ] Parallel fetch of available episodes (Binge Mode)
- [ ] Sort upcoming releases by closest time
- [ ] Implement Background mode: Notify when new episode releases
- [ ] Implement Background mode: Option to autoplay when ready / do not autoplay
- [ ] Play opening/ending only once per session
- [ ] Add optional adult provider (Private mode)
- [ ] Fetch recommendations in "new" command
- [ ] Fetch current + upcoming seasons
- [ ] Detect inactivity (mark as dropped/paused)
- [ ] Implement total daily playtime limiter
- [ ] Implement countdown delay before autoplay
- [ ] Add Discord RPC support (title, playback time, sync status)
- [ ] Handle partial airing (anime releasing in parts)
- [ ] Support complex watch order (pre-fetched list like ani-cli)
- [ ] Netflix-style transitions: Preload next chapter and play next chapter countdown
- [ ] Netflix-style transitions: Skip countdown (intro/ending) using cached timings
- [ ] Netflix-style transitions: Option to cancel via media controls
- [ ] Netflix-style transitions: Fallback to manual skip time marking and DB upload
- [ ] Add HUD for skip timing adjustments
- [ ] Add on-screen comments (Japanese-style)
- [ ] Implement advanced watch order UI
