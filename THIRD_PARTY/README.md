# Imported game audio

User-selected source: https://github.com/palemoky/fight-the-landlord/tree/main/internal/sound/gaming

Pinned upstream commit: `4494d25ac4d245211cd7d6a70f1cd27ef360c462`.

All 172 MP3 files (2,174,732 bytes) retain their upstream directory names in `Sources/DoudizhuApp/Resources/gaming`. The upstream repository LICENSE (GNU GPL v3 text) is retained as `fight-the-landlord-LICENSE`; upstream source remains linked here. The original recordings have not been verified as Huzhou dialect. `audio-manifest.json` records every file size and SHA-256; the downloader also verifies Git blob SHA-1 at import.

Run `python3 scripts/check_audio.py` to validate hashes and Apple AVAudioPlayer decoding. `python3 scripts/download_audio.py` intentionally refreshes from upstream main and rewrites the pinned manifest, so review its diff before adopting updates.

The app plays recorded voices for supported game events, male for 老周 and female for the other seats; unrecorded prompts use system speech. BGM uses the upstream normal track, default off, and ducks during narration. Hurry-up and unrelated chat clips are retained as imported assets but never triggered.
