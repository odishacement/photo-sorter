PHOTO SORTER  (Immich + best-shot picker, runs from your external HDD, Windows)
==============================================================================

INSTALL (once)
1. Copy the whole "PhotoSorter" folder to the HDD, e.g.  X:\PhotoSorter
   NTFS and exFAT both work. Do NOT reformat a drive that already has your photos.
   (The only part that dislikes exFAT is the database, and that already lives on the PC.)
   exFAT has no crash protection, so always choose Stop and then Windows "Safely remove"
   before unplugging. Keep the hidden ".env" file (it is created on first run and holds your database password).
2. Double-click INSTALL.bat.
   - If WSL (needed by Docker) is missing it installs it and asks you to restart the PC.
   - If Docker Desktop is missing it installs it, then asks you to restart the PC,
     open Docker Desktop once, and run INSTALL.bat again.
     (Docker is the only thing installed on the PC itself. Everything else stays on the HDD.)
   - It asks you to pick your photos folder (a folder, not the whole drive). It remembers it
     without the drive letter, so a changing letter is fine.
   - It downloads everything and puts a "Photo Sorter" shortcut on the desktop.

EVERY DAY: double-click the "Photo Sorter" shortcut on the desktop (or PhotoSorter.vbs on the HDD).
The Photo Sorter window opens. It shows a live status panel (Docker, photo library, low-memory mode,
photos folder, best-shot progress, last backup) and big buttons:

  Your photos
    Open Photos          - opens the Google Photos style view (timeline, People, Map, search)
    Start                - turns the photo library on (opens Docker Desktop for you if needed)
    Stop & safe unplug   - saves a backup to the HDD, stops everything, and offers to eject the HDD
  Best shots
    Check next 100       - checks the next 100 photos; opens a report (green = keep, red = would move)
    Apply this batch     - moves the red ones to bestshot-data\_similar_rejects (nothing is deleted)
    Undo last apply, Open rejects, Check all, Start over from first photo
    Keep per group       - keep the best 1 or 2 of each group of similar clicks
  Settings and help
    Update everything    - newest Photo Sorter + newest photo library; keeps your photos and settings
    Low-memory mode      - ON by default; slower but stable on 8 GB PCs
    Change photos folder, Save error log (send logs.txt when something goes wrong), Help, Open Docker

The old text menu is still there if you need it: run  PhotoSorter.bat menu

FIRST TIME IN IMMICH
- Create your account. Then Administration > External Libraries > Create library >
  Add folder (Import path) and type EXACTLY:   /external/photos
  Do NOT type E:\ or any Windows path or drive letter. Immich runs inside Docker and sees
  your photos folder under the name /external/photos. Then click Scan.
- Photos show up in batches while it keeps working. Faces, places and smart search fill in
  over the next days. Progress: Administration > Jobs.
- You never need to press Start or Missing in Administration > Jobs. Every time you press Start,
  Photo Sorter scans your External Library for new photos and starts the jobs itself: metadata and
  thumbnails first (at full speed), then faces, smart search, text search and videos once the
  thumbnails are done, then face grouping and duplicates. Anything already done is skipped, so after
  Stop and Start it carries on where it left off. Its notes are in %TEMP%\photosorter-autojobs.log.
  (It uses an Immich API key named "Photo Sorter" for this; leave it in Account Settings > API Keys.)
- Speed: with low-memory mode OFF, Photo Sorter raises thumbnail and metadata jobs to about half your
  processor threads (3 to 8 at a time). With it ON, thumbnails and metadata run 2 at a time and the
  AI parts 1 at a time. The biggest limit is reading lakhs of photos off a USB hard disk through Docker;
  a USB 3 port (blue) and plugging the HDD straight into the PC, not a hub, help the most.
- Immich sees your folder read-only, so it never changes or deletes your files.

HOW "FIND BEST SHOTS" DECIDES
- Groups photos from the same folder taken within 30 seconds of each other that look almost
  the same (bursts, several clicks of one moment).
- In each group it keeps the full-size one that is sharpest, with a small penalty for very dark
  or blown-out frames. A small resized copy never beats the original.
- It cannot judge closed eyes or expressions, so check the report before Apply.
- A batch of 100 takes a minute or two. A burst is never split between two batches.
- Photos already checked are remembered, so "start over" and the full run skip them quickly.

EXACT DUPLICATES (same file copied twice)
- Inside Immich: Utilities > Review duplicates (hides copies in the app only).
- To remove them from the HDD: Czkawka (https://github.com/qarmin/czkawka) > Duplicate Files >
  Move to a folder, check it, delete it. Then Scan again in Immich.

USING THE HDD ON ANOTHER PC
- On the new PC, double-click INSTALL.bat once (it sets up WSL and Docker, which live on each PC).
- Then Start. Photo Sorter sees the PC is new and loads your whole library (albums, people,
  settings) from the newest backup on the HDD. Your photos folder setting comes along too.
  Nothing needs rescanning.
- Moving back and forth works the same way: it always loads the newest library from the HDD.
- Always use 2 (Stop) before unplugging: Stop saves a fresh backup to the HDD. If you just unplug,
  the other PC gets the last backup instead (Immich also makes one daily at 2 AM if the PC is on).

WHERE THINGS ARE STORED
- PhotoSorter\library : thumbnails, playable video copies, daily database backups
  (library\backups). Roughly 10-20% of your collection's size.
- PhotoSorter\bestshot-data : best-shot index, report and the rejects folder.
- Immich's database sits in a Docker volume on each PC (Immich requires this on Windows).
  Its backups are in library\backups on the HDD and are loaded automatically on another PC.
