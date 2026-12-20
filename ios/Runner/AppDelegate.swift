import Flutter
import BackgroundTasks
import UIKit
import UserNotifications
import flutter_local_notifications
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    // Field tracking: plugins for the background task's engine.
    SwiftFlutterForegroundTaskPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    // The alarm's buttons (I'm working, Acknowledge) run in their own engine.
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    // Background sync (background_sync.dart): iOS wants the handler set
    // before launch ends, also on the first start.
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    // iOS keeps one refresh job per app. The tracking plugin's own (it only
    // waits 25 s) took that place, so it's left out of Info.plist, and one an
    // older version left waiting is dropped here.
    BGTaskScheduler.shared.cancel(
      taskRequestWithIdentifier: SwiftFlutterForegroundTaskPlugin.refreshIdentifier)
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "velora.outbox", earliestBeginInSeconds: NSNumber(value: 15 * 60))
    UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: [AppDelegate.closedId])
    center.removeDeliveredNotifications(withIdentifiers: [AppDelegate.closedId])
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  private static let closedId = "velora.tracking.closed"

  /// TrackingNotifications.gpsId: the notice tracking leaves with iOS ahead
  /// of time (armStopped).
  private static let stoppedId = "7002"

  private func dropStopped() {
    UNUserNotificationCenter.current().removePendingNotificationRequests(
      withIdentifiers: [AppDelegate.stoppedId])
  }

  /// TrackingJob.key (tracking_service.dart) as flutter_foreground_task keeps
  /// it: there from check-in until tracking ends.
  private static let jobKey =
    "flutter.com.pravera.flutter_foreground_task.prefs.velora.tracking.job"

  /// Closed from the app switcher while tracking: iOS stops it, so ask the SO
  /// to open Velora again. Before super, where the tracking plugin waits.
  override func applicationWillTerminate(_ application: UIApplication) {
    if UserDefaults.standard.string(forKey: AppDelegate.jobKey) != nil {
      let content = UNMutableNotificationContent()
      content.title = "Field tracking has stopped"
      content.body = "Open Velora to go on. Keep it open in the background until you check out."
      content.sound = .default
      content.interruptionLevel = .timeSensitive
      // Once the app is gone (the plugin holds it for 5 s): iOS shows no
      // banner for an app it still counts as open.
      let later = UNTimeIntervalNotificationTrigger(timeInterval: 8, repeats: false)
      UNUserNotificationCenter.current().add(
        UNNotificationRequest(identifier: AppDelegate.closedId, content: content, trigger: later))
    }
    // One notice is enough. Again after super: tracking may still tick while
    // the plugin waits there.
    dropStopped()
    super.applicationWillTerminate(application)
    dropStopped()
  }
}
