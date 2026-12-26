# Audio credits

Every sound and all music in this directory is original and synthesised by the scripts in `gen/`
(numpy, scipy, numba). No recordings or third-party samples are used.

Rebuild: `python gen/sfx.py && python gen/ambience.py && python gen/music.py`, check with `python gen/analyze.py`,
then run `tools/import.sh`. Needs `numpy scipy soundfile numba` (and `matplotlib` for `--sheet`) plus `ffmpeg` with libvorbis.
