# Changelog

What changed for the people who use the app, newest first.

## Unreleased

- The app looks for new versions once a day and can install them by itself. Settings > App has the switches, and
  "Check for Updates…" is in the SwiftTorrent menu.
- Switching between servers is faster. A server you looked at before shows its list at once and then asks only for what
  changed, and the window is no longer built again. The first connection is faster too. If a server doesn't answer, you
  see its last list, with a line above it that says so.
- In the poster view, drag from the space between the posters to select with a rectangle. With Shift it adds to the
  selection, with Command it turns posters on and off. It scrolls when you go above or below the window.
- In the poster view, a right click works on any poster, also on one that isn't selected. Its menu is always for that
  torrent.
- A finished torrent that nobody downloads from right now says "Seeding", not "Stalled (UP)", as in qBittorrent. The
  filter Stalled Uploading still finds these.
- The list has two looks. Minimal has long names and fewer columns: the state is in the progress bar, and there is one
  speed. The technical part of a name, such as `1080p.WEB.H264` or `[FitGirl Repack]`, is grey and gives way first when
  there is little room. Expanded is the list as it was, with every number. Choose in Settings > Interface; each look keeps
  its own columns. The first launch asks too, with Minimal chosen. If you already use the app, you keep Expanded.
- Columns you made wider keep their width when you go to the posters and back.
- The app is called SwiftTorrent everywhere: also to peers and trackers, and in the name of its folder in
  `~/Library/Application Support`. The old folder gets the new name by itself at the next start.
- After you remove a torrent, its files go to the Trash at once. Before, that could take ten seconds, and adding a torrent
  in that time stopped the whole app for three.
- Adding a torrent again right after you removed it can no longer put its new files in the Trash.
- Magnet links of the newer kind (v2) work in the Add dialog, and such a torrent keeps its category, tags and folder when
  its file list arrives.
- A second magnet for the same torrent brings its own trackers. The options of a magnet you removed are no longer used
  when you add it again.
- "First and last pieces first" stays on when you change the priority of a file.
- Addresses that an eMule list (.dat) allows are no longer blocked.
- With "Remove" at a share limit, the notification and your program run first. With "Remove with files", the files stay
  until your program has ended.
- RSS: several articles are added together instead of with a dialog for each, an article that is in two feeds is only
  added once, and a new feed no longer goes into a folder you removed.
- You can undo a removal on the Search and RSS pages too.
- A torrent you choose in the menu bar is always shown, also when the search field has text or another page is open.
- "Find Peers With" for several torrents changes only the switch you click.
- A click behind an open dialog no longer changes which torrents are selected.
- With a remote server, the list is right again after a command that failed.
- Renaming the files of a torrent can no longer close the app.
- A finished download always gets to its folder. When it can't be moved, because the disk isn't connected or is full, the
  app tells you, keeps the files where they are, and tries again by itself, also after a restart. Before, it stayed in
  the folder for incomplete torrents for good.
- "First and last pieces first" also works for a magnet link right away, and a magnet's name is only used to look for a
  poster once the app knows that the torrent isn't private.
- Switching to another server while one is still connecting no longer closes the app. A torrent file that is still on its
  way when you switch reaches its server, or the app tells you that it wasn't added.
- Torrents you open before the server has answered wait for it, and a line above the list says so. Before, they failed or
  got the wrong settings. If you switch to another computer or quit before that, the app asks.
- A double click on a torrent low in the list works again: the details wait for the second click before they open there.
- With a remote server, a click on a torrent no longer takes it out of the tracker filter, and Remove All Tags really
  removes all of them.
- ⌘⌫ in a text field deletes the text before the cursor. Before, it removed the selected torrents.
- With text in the file filter, Select All and Select None only change the files you see.
- A search from the RSS or Search page goes to your torrents.
- Everything goes on while the ⌘K menu is open.
- While the app is locked, the menu bar can no longer add, change or show torrents.
- Speed and Share Limits changes every torrent you chose, also one that leaves the filter while the dialog is open.
- In the poster view, a right click on the status bar no longer selects the poster under it.
- The list and the details go on under the status bar, blurred.
- In the poster view, a poster you point at has two buttons: Start or Stop, and all other actions under the dots.
- The search field only filters the list, with nothing under it. It shows its shortcut, ⌘F, and the line under the title
  says what you search for: Searching for “rick”, 1 torrent.
- In the poster view, the menu of a torrent stays still while you use it. Before, its submenus closed when a speed changed.
- Dragging a column to another place keeps hold of the same column. Before, it could switch to another one when a speed
  changed.
- The titles above the trackers, peers and files are solid, so the rows no longer show through them when you scroll. These
  tables also have their right look from the first moment.
- The + in the sidebar no longer lands on the arrow when the pointer is at the edge of a title.
- In a narrow window the list opens at the names. Before, it could open at its right end, with the names cut off.
- The empty RSS and Search pages have their buttons at the top, not in the middle.
- The About window is small and calm now. A click on the version copies it, for a bug report. The licenses have their own
  window, with a row for each part: open it from there, or with Help > Licenses.
- The first launch has a page to move from qBittorrent, right after the welcome: torrents, categories and tags, settings, and
  search plugins, each with a checkbox. The next pages then already have your answers from qBittorrent.
- Many more settings come along from qBittorrent: folders, the network interface (VPN), the proxy without its password, blocked
  addresses, the speed schedule, the queue, seeding limits, extra trackers, and RSS feeds with their rules (these stay off).
  File > Import from qBittorrent brings them too, also when there are no new torrents.
- The files, peers and pieces of a torrent are there as soon as you click it. Starting, stopping, choosing files, limits
  and other changes show right away too. Before, all of this could take up to a second.
- Opening several torrent files at once from Finder adds all of them, with your usual settings. Before, only the first one
  arrived and the others were lost.
- With a remote server, the files of a torrent show first, without waiting for the slower parts. In the dialog for a magnet
  link, the files show sooner too.
- With 50 torrents or more, the speed limits of the selected torrent no longer show as unlimited.
- Hide the details with the arrow at their top right, or drag them all the way down. A click on a torrent opens them
  again, as high as before. The button at the bottom right of the window does too, and so does dragging up from the bottom
  edge. To keep them away, turn off View > Show Details.
- ⌘K opens the menu at the top of the sidebar, to switch between this Mac and your servers. ⌘1 is this Mac, ⌘2 the first
  server, and so on (they were ⌃⌘1, ⌃⌘2), and the menu shows these keys.
  The tabs in the details are ⌃⌘1 to ⌃⌘6 now.
- Tags are always in the sidebar. Settings > Categories & Tags lists them: add, rename and
  remove them there. The dialog for a new torrent lets you choose the tags you have, and tags that no torrent uses come
  along from qBittorrent too.
- Settings > Categories & Tags lists your categories with their icon, folder and number of torrents. Add, edit and remove them
  there, choose one for new torrents, and let categories decide where torrents go (this was under Downloads).
- Uncategorized has an icon of its own, a folder with a line through it, like Untagged and Without Trackers.
- In the sidebar, the arrows that open and close a section are always visible. The + of Categories and Tags and the Edit of
  Status come when the pointer is anywhere on that line, also over the arrow.
- The icons of the categories turn grey like the others when the window isn't in front.
- Your torrents are in Spotlight: type a name, press Return, and SwiftTorrent opens with it selected. New actions there
  and in Shortcuts: Open Torrent, Show Torrent in Finder and Search Torrents. Settings > General can turn the torrents
  off, and they are never there while SwiftTorrent has a password.
- The settings have a window like System Settings: the pages are in a sidebar, and you can search for a setting. What was
  under Behavior is now in General and Interface.
- Settings > Remote Servers lists the qBittorrent servers you control: whether each one answers, its version, and buttons
  to add, change, sort and remove them. Adding one there leaves the main window as it is.
- A new dialog to add or edit a server. It shows the computer, says next to the field what is wrong, and shows where to
  find the address in qBittorrent. Changing only the name doesn't need a connection any more.
- A server has the icon of its computer: Windows, Mac, Linux or NAS. SwiftTorrent finds it out by itself, and you can
  choose another one when you edit the server.
- Space on a torrent file in Finder shows what is in it: the name, the full size, all the files in their folders, the
  tracker and the date.
- The first launch asks a few short questions in a small window: the downloads folder, opening torrents and magnet links,
  your torrents from qBittorrent, notifications, how much to share, light or dark, and the menu bar. Help > Welcome to
  SwiftTorrent shows it again.
- New people get the Downloads folder, and torrents stop at twice as much shared as downloaded. Nothing changes for people
  who already use the app.
- A new icon: a white cloud on blue, with its tail in the wind. It is in the menu bar too.
- Torrent files and unfinished downloads have the same cloud in Finder. An unfinished one has a progress bar on it.
- A shorter sidebar: five statuses to start with, and the rest under More. Point at Status and click Edit to choose
  your own. Errored comes by itself, in red, when there is one.
- One "All" in the sidebar, at the top. No choice under Categories, Tags or Trackers means all of them. Click a chosen
  row again to take it off; two together, like Stalled and Movies, still work.
- Quieter titles above the columns: small, grey, and in line with the values. Only the sorted one is dark. Pull
  the short line between two of them to make a column wider.
- Under the title: how many torrents the list has, and how many download now.
- Fast with thousands of torrents. Before, 1,000 already kept the app busy all the time.
- Actions for the Shortcuts app, Spotlight and Siri: add torrents, find, start and stop them, and slow down until a
  time you choose.
- Space shows what is in a finished torrent, as in Finder. It is in the menus too: Quick Look, ⌘Y.
- The Category menu shows the icons of the categories.
- A calmer list: numbers stand on the right, zeros are left out, stopped and finished torrents are grey,
  and there are no lines between the rows. Settings > Interface can turn the stripes off. The columns start
  in a new order.
- Selected rows are blue from edge to edge with white in them, as in Music. They are grey while you use another part of
  the window.
- Groups, as in Finder: View > Use Groups, and Group By status, category, tracker or date added.
  Click the title of a group to close it.
- New status icons in two tones, also in the sidebar. The ones for metadata, checking and moving are animated.
  Settings > Interface can stop that, or bring back the circles.
- Every colour has one meaning: green downloads, blue seeds or is finished, orange is stuck, red is an error, purple is
  a short job, grey rests. They are easier to read in the dark.
- Choose a light or dark appearance, or the one of your Mac: Settings > Interface.
- Shorter context menus with icons: what you do often is on top, the rest is in Options and More.
  "Ask Siri" is gone from them.
- All dialogs are new, and look and work the same. The Add dialog has the files on the left and every
  choice on the right, and says whether it fits on the disk.
- Rename Files shows the new names before you rename, Limits has a switch for each limit, and a new
  category can get its own folder right away.
- A message when the disk is full, and "Try Again" when a download or a server didn't answer.
- Adding a torrent that is already in the list shows a card with it, takes you to it, and can add the
  new trackers.
  The trackers of private torrents stay as they are.
- The chosen filters in the sidebar have a soft grey fill instead of a blue one.
- Choosing a filter no longer makes the other chosen filters flicker.
- Point at Categories or Tags in the sidebar for a plus button, instead of "New Category" at the bottom.
- A double click on the line between two column titles fits the column to its content.
- The details open when you click a torrent, and close when none is selected.
  Their button is gone from the toolbar; View > Show Details turns them off and on.
- Make SwiftTorrent the default app for torrent files and magnet links: Settings > General.
- Posters for films and TV shows, and covers for games: in the details, and in a view with only posters
  (the switch in the toolbar). They are off at first: Settings > Interface > Posters. Films need a free
  key from TMDB. The titles of private torrents are never sent.
- Categories have icons. The app chooses one that fits the name; right-click a category to change it.
- Torrent files and unfinished downloads (`.!qB`) have their own icons in Finder.
- The file lists show a coloured icon for every kind of file: videos, music, pictures, subtitles,
  text, archives and disc images. The Add dialog has them too.
- A right click selects the row under it, without a border around it.
- SwiftTorrent looks for new versions and installs them.
- The About window shows the licenses of what the app is built with.

## Before 0.0.1

Never given out.

- A Mac app in look and feel: toolbar, menus, settings, blue theme, compact tables.
- Each sidebar section keeps its own filter, so you can see Stalled + Movies.
- A menu bar panel, with speeds you can set up, and speeds on the Dock icon.
- Removing a torrent moves its files to the Trash, and can be undone for 10 seconds.
- Search plugins, RSS with rules, web access, automation, watched folders, a torrent creator, a log
  and statistics.
- IP filter, proxy, speed schedule, share limits and most other settings of qBittorrent.
- Control of other qBittorrent servers.
- Import of torrents and settings from qBittorrent.
- The very first version: downloads and seeds torrents with libtorrent.
