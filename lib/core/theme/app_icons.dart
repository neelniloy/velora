// Every icon in the app comes from here (design guide §5): Lucide line icons
// only, one weight, the same icon for the same thing everywhere.
//
// The guide asks for a 1.75 stroke. The package ships fixed weights, so the
// weight is chosen here once: compare against the web and change this import
// (and the class name below) if it looks too heavy or too light.
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';

typedef _L = LucideIcons300;

abstract final class AppIcons {
  static const IconData home = _L.house;
  static const IconData newInvoice = _L.filePlus;
  static const IconData plus = _L.plus;
  static const IconData invoices = _L.receiptText; // `receipt` has a $ sign
  static const IconData outlets = _L.store;
  static const IconData products = _L.package;
  static const IconData targets = _L.target;
  static const IconData primarySales = _L.truck;
  static const IconData collections = _L.wallet;
  static const IconData reports = _L.chartColumn;
  static const IconData field = _L.mapPin;
  static const IconData attendance = _L.clock;
  static const IconData selfie = _L.camera;
  static const IconData camera = _L.camera;
  static const IconData image = _L.image;
  static const IconData edit = _L.pencil;
  static const IconData userOff = _L.userX;
  static const IconData notifications = _L.bell;
  static const IconData announcements = _L.megaphone;
  static const IconData payslips = _L.banknote;
  static const IconData leave = _L.treePalm;
  static const IconData document = _L.fileText;
  static const IconData users = _L.users;
  static const IconData zones = _L.map;
  static const IconData distributors = _L.building2;
  static const IconData settings = _L.settings;
  static const IconData syncOk = _L.cloudCheck;
  static const IconData syncPending = _L.cloudUpload;
  static const IconData syncFailed = _L.cloudAlert;
  static const IconData offline = _L.cloudOff;
  static const IconData gpsOff = _L.mapPinOff;
  static const IconData alarm = _L.siren;
  static const IconData call = _L.phone;
  static const IconData more = _L.ellipsisVertical;
  static const IconData backIos = _L.chevronLeft;
  static const IconData backAndroid = _L.arrowLeft;
  static const IconData chevronRight = _L.chevronRight;
  static const IconData chevronDown = _L.chevronDown;
  static const IconData error = _L.circleAlert;
  static const IconData check = _L.check;
  static const IconData eye = _L.eye;
  static const IconData eyeOff = _L.eyeOff;
  static const IconData logOut = _L.logOut;
  static const IconData user = _L.user;
  static const IconData shield = _L.shieldCheck;
  static const IconData roles = _L.userCog;
  static const IconData key = _L.keyRound;
  static const IconData minus = _L.minus;
  static const IconData search = _L.search;
  static const IconData filter = _L.slidersHorizontal;
  static const IconData arrowUpRight = _L.arrowUpRight;
  static const IconData refresh = _L.refreshCw;
  static const IconData warning = _L.triangleAlert;
  static const IconData calendar = _L.calendar;
  static const IconData cancel = _L.circleX;
  static const IconData copy = _L.copy;
  static const IconData share = _L.share2;
  static const IconData download = _L.download;
  static const IconData note = _L.stickyNote;
  static const IconData morning = _L.sun;
  static const IconData evening = _L.sunset;
  static const IconData night = _L.moon;
}
