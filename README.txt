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

EVERY DAY: double-click PhotoSorter.bat (or the desktop shortcut) and pick from the menu.
Docker Desktop must be open first.

  1 Start   - opens http://localhost:2283 (timeline, People, Map, search, albums, videos)
  2 Stop    - always do this before unplugging the HDD
  3 Update everything - the update button. Downloads the newest Photo Sorter scripts from
              github.com/odishacement/photo-sorter, then the newest Immich v3 and best-shot tool.
              Your settings, photos, thumbnails and best-shot data are kept.
  4 Best shots, next batch - looks at the next 100 photos only (a minute or two) and opens
                    report.html: green = keep, red = would be moved. Moves nothing.
  5 Apply this batch - moves the red ones to PhotoSorter\bestshot-data\_similar_rejects
    Repeat 4 then 5 as often as you like; it remembers where it stopped, even after a restart.
  6 Undo last Apply  - puts them all back
  7 Open rejects folder - look through, then delete it yourself when happy
  8 Change photos folder
  9 Start over from the first photo (e.g. after adding new photos)
 10 Check ALL photos in one long run (hours for lakhs of photos, can be stopped and resumed)
 11 Status and error log - saves logs.txt (opens in Notepad) to send when something goes wrong
 12 Low-memory mode ON/OFF - ON by default: one job at a time and a memory cap on the AI part.
    Slower, but stops "Server Offline" crashes on PCs with little RAM. While it is ON, the
    job settings in Immich's Administration page are locked.

IF THE SERVER KEEPS GOING OFFLINE
- Make sure low-memory mode is ON (shown at the top of the menu).
- Run SET-WSL-MEMORY.bat once: gives Docker a fixed RAM share plus 8 GB swap.
  9 Start over from the first photo (e.g. after adding new photos)
 10 Check ALL photos in one long run (hours for lakhs of photos, can be stopped and resumed)
 11 Status and error log - saves logs.txt (opens in Notepad) to send when something goes wrong
 12 Low-memory mode ON/OFF - ON by default: one job at a time and a memory cap on the AI part.
    Slower, but stops "Server Offline" crashes on PCs with little RAM. While it is ON, the
    job settings in Immich's Administration page are locked.

IF THE SERVER KEEPS GOING OFFLINE
- Make sure low-memory mode is ON (shown at the top of the menu).
- Run SET-WSL-MEMORY.bat once: gives Docker a fixed RAM share plus 8 GB swap.

FIRST TIME IN IMMICH
- Create your account. Then Administration > External Libraries > Create library >
  Add folder (Import path) and type EXACTLY:   /external/photos
  Do NOT type E:\ or any Windows path or drive letter. Immich runs inside Docker and sees
  your photos folder under the name /external/photos. Then click Scan.
- Photos show up in batches while it keeps working. Faces, places and smart search fill in
  over the next days. Progress: Administration > Jobs (lower concurrency if the PC is slow).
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
