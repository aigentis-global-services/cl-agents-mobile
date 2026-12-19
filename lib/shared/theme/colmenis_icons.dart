import 'package:flutter/widgets.dart';

/// Tabler 3.46.0 icons for the mobile icon preview.
///
/// Semantic names preserve existing call sites; artwork matches colmenis-app.
/// Native iOS controls share Tabler artwork except Back and Close navigation.
abstract final class ColmenisIcons {
  /// Tabler `filter-2`. Referenced from Dart so release icon pruning retains it.
  static const filter2 = IconData(0x1014b, fontFamily: 'ColmenisTabler');

  static const cornerUpLeft = IconData(0xeb77, fontFamily: 'ColmenisTabler');
  static const droplet = IconData(0xea97, fontFamily: 'ColmenisTabler');

  static const edit = IconData(0xea98, fontFamily: 'ColmenisTabler');

  /// Tabler `qrcode`.
  static const qrcode = IconData(0xeb11, fontFamily: 'ColmenisTabler');

  /// Tabler `text-size`.
  static const aLargeSmall = IconData(0xf2b1, fontFamily: 'ColmenisTabler');

  /// Tabler `activity`.
  static const activity = IconData(0xed23, fontFamily: 'ColmenisTabler');

  /// Tabler `archive`.
  static const archive = IconData(0xea0b, fontFamily: 'ColmenisTabler');

  /// Tabler `restore`.
  static const archiveRestore = IconData(0xfafd, fontFamily: 'ColmenisTabler');

  /// Tabler `arrow-down`.
  static const arrowDown = IconData(0xea16, fontFamily: 'ColmenisTabler');

  /// Tabler `arrow-left`.
  static const arrowLeft = IconData(0xea19, fontFamily: 'ColmenisTabler');

  /// Tabler `arrows-exchange`.
  static const arrowLeftRight = IconData(0xf1f4, fontFamily: 'ColmenisTabler');

  /// Tabler `arrow-up`.
  static const arrowUp = IconData(0xea25, fontFamily: 'ColmenisTabler');

  /// Tabler `arrows-sort`.
  static const arrowUpDown = IconData(0xeb5a, fontFamily: 'ColmenisTabler');

  /// Tabler `at`.
  static const atSign = IconData(0xea2b, fontFamily: 'ColmenisTabler');

  /// Tabler `bell`.
  static const bell = IconData(0xea35, fontFamily: 'ColmenisTabler');

  /// Tabler `bell-off`.
  static const bellOff = IconData(0xece9, fontFamily: 'ColmenisTabler');

  /// Tabler `bell-ringing`.
  static const bellRing = IconData(0xed07, fontFamily: 'ColmenisTabler');

  /// Tabler `bold`.
  static const bold = IconData(0xeb7b, fontFamily: 'ColmenisTabler');

  /// Tabler `robot`.
  static const bot = IconData(0xf00b, fontFamily: 'ColmenisTabler');

  /// Tabler `brain`.
  static const brain = IconData(0xf59f, fontFamily: 'ColmenisTabler');

  /// Tabler `calendar-time`.
  static const calendarClock = IconData(0xee21, fontFamily: 'ColmenisTabler');

  /// Tabler `camera`.
  static const camera = IconData(0xea54, fontFamily: 'ColmenisTabler');

  /// Tabler `camera-off`.
  static const cameraOff = IconData(0xecee, fontFamily: 'ColmenisTabler');

  /// Tabler `check`.
  static const check = IconData(0xea5e, fontFamily: 'ColmenisTabler');

  /// Tabler `checks`.
  static const checkCheck = IconData(0xebaa, fontFamily: 'ColmenisTabler');

  /// Tabler `chevron-down`.
  static const chevronDown = IconData(0xea5f, fontFamily: 'ColmenisTabler');

  /// Tabler `chevron-left`.
  static const chevronLeft = IconData(0xea60, fontFamily: 'ColmenisTabler');

  /// Tabler `chevron-right`.
  static const chevronRight = IconData(0xea61, fontFamily: 'ColmenisTabler');

  /// Tabler `chevron-up`.
  static const chevronUp = IconData(0xea62, fontFamily: 'ColmenisTabler');

  /// Tabler `circle`.
  static const circle = IconData(0xea6b, fontFamily: 'ColmenisTabler');

  /// Tabler `alert-circle`.
  static const circleAlert = IconData(0xea05, fontFamily: 'ColmenisTabler');

  /// Tabler `circle-check`.
  static const circleCheck = IconData(0xea67, fontFamily: 'ColmenisTabler');

  /// Tabler `circle-dashed`.
  static const circleDashed = IconData(0xed27, fontFamily: 'ColmenisTabler');

  /// Tabler `circle-dot`.
  static const circleDot = IconData(0xefb1, fontFamily: 'ColmenisTabler');

  /// Tabler `circle-x`.
  static const circleX = IconData(0xea6a, fontFamily: 'ColmenisTabler');

  /// Tabler `clock`.
  static const clock = IconData(0xea70, fontFamily: 'ColmenisTabler');

  /// Tabler `clock-hour-3`.
  static const clock3 = IconData(0xf318, fontFamily: 'ColmenisTabler');

  /// Tabler `hourglass`: a channel with a limited lifetime.
  static const clockFading = IconData(0xef93, fontFamily: 'ColmenisTabler');

  /// Tabler `code`.
  static const code = IconData(0xea77, fontFamily: 'ColmenisTabler');

  /// Tabler `coffee`.
  static const coffee = IconData(0xef0e, fontFamily: 'ColmenisTabler');

  /// Tabler `compass`.
  static const compass = IconData(0xea79, fontFamily: 'ColmenisTabler');

  /// Tabler `copy`.
  static const copy = IconData(0xea7a, fontFamily: 'ColmenisTabler');

  /// Tabler `download`.
  static const download = IconData(0xea96, fontFamily: 'ColmenisTabler');

  /// Tabler `dots`.
  static const ellipsis = IconData(0xea95, fontFamily: 'ColmenisTabler');

  /// Tabler `dots-vertical`.
  static const ellipsisVertical = IconData(
    0xea94,
    fontFamily: 'ColmenisTabler',
  );

  /// Tabler `external-link`.
  static const externalLink = IconData(0xea99, fontFamily: 'ColmenisTabler');

  /// Tabler `file`.
  static const file = IconData(0xeaa4, fontFamily: 'ColmenisTabler');

  /// Tabler `file-pencil`.
  static const filePen = IconData(0xf039, fontFamily: 'ColmenisTabler');

  /// Tabler `file-text`.
  static const fileText = IconData(0xeaa2, fontFamily: 'ColmenisTabler');

  /// Tabler `fingerprint`.
  static const fingerprint = IconData(0xebd1, fontFamily: 'ColmenisTabler');

  /// Tabler `flag`.
  static const flag = IconData(0xeaa6, fontFamily: 'ColmenisTabler');

  /// Tabler `cube-3d-sphere`, matching the desktop workspace control.
  static const workspace = IconData(0xecd7, fontFamily: 'ColmenisTabler');

  /// Tabler `folder`.
  static const folder = IconData(0xeaad, fontFamily: 'ColmenisTabler');

  /// Tabler `folder-code`.
  static const folderGit2 = IconData(0xf90f, fontFamily: 'ColmenisTabler');

  /// Tabler `folder-symlink`.
  static const folderInput = IconData(0xf91b, fontFamily: 'ColmenisTabler');

  /// Tabler `folder-minus`.
  static const folderMinus = IconData(0xeaaa, fontFamily: 'ColmenisTabler');

  /// Tabler `folder-plus`.
  static const folderPlus = IconData(0xeaab, fontFamily: 'ColmenisTabler');

  /// Tabler `carousel-horizontal`.
  static const galleryThumbnails = IconData(
    0xf659,
    fontFamily: 'ColmenisTabler',
  );

  /// Tabler `git-pull-request`.
  static const gitPullRequest = IconData(0xeab6, fontFamily: 'ColmenisTabler');

  /// Tabler `hash`.
  static const hash = IconData(0xeabc, fontFamily: 'ColmenisTabler');

  /// Tabler `headphones-off`.
  static const headphoneOff = IconData(0xed1d, fontFamily: 'ColmenisTabler');

  /// Tabler `headphones`.
  static const headphones = IconData(0xeabd, fontFamily: 'ColmenisTabler');

  /// Tabler `heart`.
  static const heart = IconData(0xeabe, fontFamily: 'ColmenisTabler');

  /// Tabler `home`.
  static const house300 = IconData(0xeac1, fontFamily: 'ColmenisTabler');

  /// Tabler `home`.
  static const house500 = IconData(0xeac1, fontFamily: 'ColmenisTabler');

  /// Tabler `photo`.
  static const image = IconData(0xeb0a, fontFamily: 'ColmenisTabler');

  /// Tabler `photo-off`.
  static const imageOff = IconData(0xecf6, fontFamily: 'ColmenisTabler');

  /// Tabler `library-photo`.
  static const images = IconData(0xfd4a, fontFamily: 'ColmenisTabler');

  /// Tabler `inbox`.
  static const inbox300 = IconData(0xeac4, fontFamily: 'ColmenisTabler');

  /// Tabler `inbox`.
  static const inbox500 = IconData(0xeac4, fontFamily: 'ColmenisTabler');

  /// Tabler `italic`.
  static const italic = IconData(0xeb93, fontFamily: 'ColmenisTabler');

  /// Tabler `key`.
  static const key = IconData(0xeac7, fontFamily: 'ColmenisTabler');

  /// Tabler `layout-grid`.
  static const layoutGrid = IconData(0xedba, fontFamily: 'ColmenisTabler');

  /// Tabler `leaf`.
  static const leaf = IconData(0xed4f, fontFamily: 'ColmenisTabler');

  /// Tabler `bulb`.
  static const lightbulb = IconData(0xea51, fontFamily: 'ColmenisTabler');

  /// Tabler `link`.
  static const link = IconData(0xeade, fontFamily: 'ColmenisTabler');

  /// Tabler `link`.
  static const link2 = IconData(0xeade, fontFamily: 'ColmenisTabler');

  /// Tabler `loader-2`.
  static const loaderCircle = IconData(0xf226, fontFamily: 'ColmenisTabler');

  /// Tabler `lock`.
  static const lock = IconData(0xeae2, fontFamily: 'ColmenisTabler');

  /// Tabler `login`.
  static const logIn = IconData(0xeba7, fontFamily: 'ColmenisTabler');

  /// Tabler `logout`.
  static const logOut = IconData(0xeba8, fontFamily: 'ColmenisTabler');

  /// Tabler `mail`.
  static const mail = IconData(0xeae5, fontFamily: 'ColmenisTabler');

  /// Tabler `mail-check`.
  static const mailCheck = IconData(0xf939, fontFamily: 'ColmenisTabler');

  /// Tabler `mail-opened`.
  static const mailOpen = IconData(0xeae4, fontFamily: 'ColmenisTabler');

  /// Tabler `message-circle`.
  static const messageCircle = IconData(0xeaed, fontFamily: 'ColmenisTabler');

  /// Tabler `message`.
  static const messageSquare = IconData(0xeaef, fontFamily: 'ColmenisTabler');

  /// Tabler `message-reply`.
  static const messageSquareReply = IconData(
    0xfd4d,
    fontFamily: 'ColmenisTabler',
  );

  /// Tabler `message-2`.
  static const messageSquareText = IconData(
    0xeaec,
    fontFamily: 'ColmenisTabler',
  );

  /// Tabler `messages`.
  static const messagesSquare = IconData(0xeb6c, fontFamily: 'ColmenisTabler');

  /// Tabler `microphone`.
  static const mic = IconData(0xeaf0, fontFamily: 'ColmenisTabler');

  /// Tabler `microphone-off`.
  static const micOff = IconData(0xed16, fontFamily: 'ColmenisTabler');

  /// Tabler `moon`.
  static const moon = IconData(0xeaf8, fontFamily: 'ColmenisTabler');

  /// Tabler `palette`.
  static const palette = IconData(0xeb01, fontFamily: 'ColmenisTabler');

  /// Tabler `player-pause`.
  static const pause = IconData(0xed45, fontFamily: 'ColmenisTabler');

  /// Tabler `pencil`.
  static const pencil = IconData(0xeb04, fontFamily: 'ColmenisTabler');

  /// Tabler `phone-off`.
  static const phoneOff = IconData(0xecf5, fontFamily: 'ColmenisTabler');

  /// Tabler `plane`.
  static const plane = IconData(0xeb6f, fontFamily: 'ColmenisTabler');

  /// Tabler `player-play`.
  static const play = IconData(0xed46, fontFamily: 'ColmenisTabler');

  /// Tabler `plus`.
  static const plus = IconData(0xeb0b, fontFamily: 'ColmenisTabler');

  /// Tabler `radio`.
  static const radio = IconData(0xef2d, fontFamily: 'ColmenisTabler');

  /// Tabler `rotate`.
  static const refreshCcw = IconData(0xeb16, fontFamily: 'ColmenisTabler');

  /// Tabler `rotate-clockwise`.
  static const refreshCw = IconData(0xeb15, fontFamily: 'ColmenisTabler');

  /// Tabler `face-id`.
  static const scanFace = IconData(0xea9b, fontFamily: 'ColmenisTabler');

  /// Tabler `scan`.
  static const scanLine = IconData(0xebc8, fontFamily: 'ColmenisTabler');

  /// Tabler `search`.
  static const search = IconData(0xeb1c, fontFamily: 'ColmenisTabler');

  /// Tabler `search`.
  static const search300 = IconData(0xeb1c, fontFamily: 'ColmenisTabler');

  /// Tabler `search`.
  static const search500 = IconData(0xeb1c, fontFamily: 'ColmenisTabler');

  /// Tabler `search-off`.
  static const searchX = IconData(0xf19c, fontFamily: 'ColmenisTabler');

  /// Tabler `settings`.
  static const settings = IconData(0xeb20, fontFamily: 'ColmenisTabler');

  /// Tabler `share`.
  static const share = IconData(0xeb21, fontFamily: 'ColmenisTabler');

  /// Tabler `share`.
  static const share2 = IconData(0xeb21, fontFamily: 'ColmenisTabler');

  /// Tabler `shield`.
  static const shield = IconData(0xeb24, fontFamily: 'ColmenisTabler');

  /// Tabler `shield-exclamation`.
  static const shieldAlert = IconData(0xf9c6, fontFamily: 'ColmenisTabler');

  /// Tabler `shield-check`.
  static const shieldCheck = IconData(0xeb22, fontFamily: 'ColmenisTabler');

  /// Tabler `mood-smile`.
  static const smile = IconData(0xeaf7, fontFamily: 'ColmenisTabler');

  /// Tabler `mood-plus`.
  static const smilePlus = IconData(0xf7b9, fontFamily: 'ColmenisTabler');

  /// Tabler `sparkles`.
  static const sparkles = IconData(0xf6d7, fontFamily: 'ColmenisTabler');

  /// Tabler `square`.
  static const square = IconData(0xeb2c, fontFamily: 'ColmenisTabler');

  /// Tabler `code-dots`.
  static const squareCode = IconData(0xf61a, fontFamily: 'ColmenisTabler');

  /// Tabler `star`.
  static const star = IconData(0xeb2e, fontFamily: 'ColmenisTabler');

  /// Tabler `star-off`.
  static const starOff = IconData(0xed62, fontFamily: 'ColmenisTabler');

  /// Tabler `strikethrough`.
  static const strikethrough = IconData(0xeb9e, fontFamily: 'ColmenisTabler');

  /// Tabler `sun`.
  static const sun = IconData(0xeb30, fontFamily: 'ColmenisTabler');

  /// Tabler `sun-moon`.
  static const sunMoon = IconData(0xf4a3, fontFamily: 'ColmenisTabler');

  /// Tabler `camera-rotate`.
  static const switchCamera = IconData(0xee22, fontFamily: 'ColmenisTabler');

  /// Tabler `trash`.
  static const trash2 = IconData(0xeb41, fontFamily: 'ColmenisTabler');

  /// Tabler `alert-triangle`.
  static const triangleAlert = IconData(0xea06, fontFamily: 'ColmenisTabler');

  /// Tabler `user`.
  static const user = IconData(0xeb4d, fontFamily: 'ColmenisTabler');

  /// Tabler `user-minus`.
  static const userMinus = IconData(0xeb4a, fontFamily: 'ColmenisTabler');

  /// Tabler `user-plus`.
  static const userPlus = IconData(0xeb4b, fontFamily: 'ColmenisTabler');

  /// Tabler `user`.
  static const userRound = IconData(0xeb4d, fontFamily: 'ColmenisTabler');

  /// Tabler `users`.
  static const users = IconData(0xebf2, fontFamily: 'ColmenisTabler');

  /// Tabler `video`.
  static const video = IconData(0xed22, fontFamily: 'ColmenisTabler');

  /// Tabler `video-off`.
  static const videoOff = IconData(0xed20, fontFamily: 'ColmenisTabler');

  /// Tabler `ball-volleyball`.
  static const volleyball = IconData(0xec2b, fontFamily: 'ColmenisTabler');

  /// Tabler `volume`.
  static const volume2 = IconData(0xeb51, fontFamily: 'ColmenisTabler');

  /// Tabler `volume-off`.
  static const volumeX = IconData(0xf1c3, fontFamily: 'ColmenisTabler');

  /// Tabler `wifi-off`.
  static const wifiOff = IconData(0xecfa, fontFamily: 'ColmenisTabler');

  /// Tabler `tool`.
  static const wrench = IconData(0xeb40, fontFamily: 'ColmenisTabler');

  /// Tabler `x`.
  static const x = IconData(0xeb55, fontFamily: 'ColmenisTabler');
}
