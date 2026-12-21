# Tidy Media Names

A double-click tool for Windows that renames messy movie and TV files into the
folder and file names that **Jellyfin**, **Plex** and **Emby** recognize, so
your library matches the right posters and episode info.

```
Before                                                    After
Movies\Some.Movie.2019.1080p.BluRay.x264-GROUP.mkv   ->   Movies\Some Movie (2019)\Some Movie (2019).mkv
Movies\Another Film And The Sequel (2010) [1080p]\…  ->   Movies\Another Film and the Sequel (2010)\Another Film and the Sequel (2010).mp4
TV Shows\My Show\My.Show.S02E01.Pilot.1080p.WEB.mkv  ->   TV Shows\My Show\Season 02\My Show S02E01.mkv
TV Shows\My Show\[Group] My Show - 20.mkv            ->   TV Shows\My Show\Season 02\My Show S02E08.mkv
```

## Features

- **Movies:** finds the title and year in the file or folder name, strips the
  extra tags (resolution, source, codec, group names, website prefixes) and
  puts each movie in its own `Title (Year)` folder.
- **TV shows:** reads `S01E01`-style numbers and files each episode as
  `Show\Season 01\Show S01E01.ext`.
- **Shows numbered straight through** (like `Show - 20`): converts the overall
  number to season and episode using episode counts you set.
- **Subtitles move with their video** (`.srt`, `.ass`, `.vtt` and more), keeping
  language tags like `.en.srt`.
- **Preview first.** It lists every planned rename and changes nothing until you
  type `Y`.
- **Safe to run anytime.** Files changed in the last 15 minutes or open in
  another program are skipped, so in-progress copies and downloads are left
  alone. Run it again later to pick them up.
- **Never deletes files.** It only renames and moves. The one thing it removes
  is a folder inside the TV folder that has been left completely empty.
- **Keeps a log** of every rename in `TidyMediaNames-log.txt`.

## Quick start

1. Download `TidyMediaNames.ps1` and `TidyMediaNames.bat`.
2. Put both in the folder that holds your `Movies` and `TV Shows` folders
   (for example the root of your media drive).
3. Double-click **TidyMediaNames.bat**.
4. Check the preview, then type `Y` and press Enter.
5. Let your media server rescan the library.

## Options

Run it from PowerShell to change the defaults:

```powershell
.\TidyMediaNames.ps1 -MediaRoot "D:\Media" -MoviesFolder "Films" -TVFolder "Shows"
.\TidyMediaNames.ps1 -Preview          # show the plan and stop
.\TidyMediaNames.ps1 -Yes              # no confirmation (for scheduled runs)
.\TidyMediaNames.ps1 -MinAgeMinutes 60 # wait longer before touching new files
```

## Settings

Near the top of `TidyMediaNames.ps1`:

- **`$AbsoluteSeasons`**: for shows whose files count episodes straight through.
  The key is the show's folder name and the value lists each season's episode
  count in order:
  ```powershell
  $AbsoluteSeasons = @{
      'Solo Leveling' = @(12, 13)   # episode 20 -> S02E08
  }
  ```
- **`$TitleFixes`**: exact titles to use where the automatic cleanup gets the
  wording wrong (the key is the cleaned title in lower case without apostrophes).

## Good to know

- If a title contains a word that is also a common release tag (for example
  "Web" or "Dual"), the tool skips that movie instead of guessing. Rename it by
  hand or add it to `$TitleFixes`.
- Your media server may treat renamed files as new items, so watched status can
  reset for those.
- Requires Windows PowerShell 5.1 (built into Windows 10 and 11) or PowerShell 7.

## License

MIT. See [LICENSE](LICENSE).
