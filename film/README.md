# The film

Tern can direct a film of itself: `tern film` replays an app headlessly and moves a camera through it. So nothing here is a mockup. Every frame is this plugin running on the [demo data](../demo/tokscale.mjs).

```sh
PATH="$PWD/demo/bin:$PATH" tern film --run film/render.lua film.mp4 --draft
```

Leave out `--draft` for 1080p at 60 fps. You need `ffmpeg` and Node.js; run it from a folder outside the package if you have linked it, or Tern reloads the plugin for each file written.

| | |
| --- | --- |
| `film.lua` | The takes, the camera and the end card, in beats |
| `render.lua` | Resolves the edit, scores it, renders it |
| `score.lua` | The tune: a clock runs down in A minor and comes home to C |
| `voices.lua`, `mix.lua` | The instruments and the mixing desk |

The sequencer, instruments and mixing desk come from the score of [Tern's launch film](https://github.com/stencil-hq/tern/tree/main/lib/film/examples/launch-video), © 2026 Stencil Labs, Inc., under the [MIT license](LICENSE-tern).

`tern film film/film.lua --mute --draft --sheet 2,14,30,57 --out sheet.png` renders single beats, which is the quick way to work on a shot.
