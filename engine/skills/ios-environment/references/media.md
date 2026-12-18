# Video and audio

For `ffmpeg` and `ffprobe`: what they read and write here, and how they differ from a desktop.

FFmpeg 9.0 is built into the app: `ffmpeg` and `ffprobe` work as on a desktop for inspecting, cutting, converting and analysing media files.

- **Reads nearly everything:** MP4 and MOV (iPhone HEVC included), MKV, WebM, AVI, MPEG-TS, FLV, WAV, MP3, FLAC, Ogg, Opus, images and subtitle files. All of FFmpeg's built-in filters work: `scale`, `crop`, `fps`, `select`, `tile`, `volumedetect`, `silencedetect`, `loudnorm` and the rest. `-f null -` works for analysis.
- **H.264 and HEVC come from the phone's hardware encoder:** `-c:v h264_videotoolbox -b:v 4M`, or `hevc_videotoolbox`. H.264 is the default for `.mp4`, `.mov` and `.mkv`. Set a bitrate: `-crf` and `-preset` do not apply. `mjpeg`, `png`, `gif`, `mpeg4`, `prores_ks` and `ffv1` also encode. Audio: `aac`, `flac`, `alac`, `pcm_s16le` (WAV).
- **Not built in:** `libx264`, `libx265`, `libvpx`, `libaom`, `libmp3lame`. So there is no VP8, VP9, AV1 or MP3 encoding, and `.webm` and `.mp3` cannot be written. Write H.264 MP4 and AAC `.m4a` instead; an MP3 can only come from a pure-JavaScript or pure-Python encoder, not from FFmpeg. Filters that need outside libraries do not exist either: `subtitles`/`ass` (burning in subtitles) and `drawtext`. Neither does `-f lavfi` as an input.
- **Work with files, by path.** There is no network input: download with `curl` first. Do not pipe media through the shell: in a pipe or a `<` redirect, binary data is corrupted. Writing to stdout (`-f wav -`) works only as a whole command on its own.
- **Pass `-y` to overwrite.** Nothing prompts. Without it ffmpeg stops at an existing file, and still exits 0.
- **One at a time.** A second `ffmpeg` or `ffprobe` waits until the running one finishes. Stopping a command stops `ffmpeg` cleanly; `ffprobe` runs to its end.
- **Only from the shell.** Python's `subprocess` cannot run it, so packages that call `ffmpeg` (`moviepy`, `pydub`) do not work. Run `ffmpeg` in a command instead.
- Decoding runs on the CPU. For long or 4K videos, limit the work with `-ss`, `-t` and `fps=`.
