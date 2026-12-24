import UIKit

import Flutter
import GoogleMaps
import HealthKit
import Photos

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GMSServices.provideAPIKey("AIzaSyAhiNjvBpWvH1VVuoRGU5J3WnjVPFIzkE4")
    GeneratedPluginRegistrant.register(with: self)
    if let reminderRegistrar = registrar(forPlugin: "GymFeedReminderTimeZone") {
      let channel = FlutterMethodChannel(name: "gymfeed/reminders", binaryMessenger: reminderRegistrar.messenger())
      channel.setMethodCallHandler { call, result in
        if call.method == "timeZone" {
          result(TimeZone.current.identifier)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
    if let galleryRegistrar = registrar(forPlugin: "GymFeedGallery") {
      let channel = FlutterMethodChannel(name: "gymfeed/gallery", binaryMessenger: galleryRegistrar.messenger())
      channel.setMethodCallHandler { call, result in
        guard call.method == "savePhoto",
              let path = (call.arguments as? [String: Any])?["path"] as? String else {
          return result(FlutterMethodNotImplemented)
        }
        let save = { (status: PHAuthorizationStatus) in
          guard status == .authorized || status == .limited else {
            return DispatchQueue.main.async { result("denied") }
          }
          PHPhotoLibrary.shared().performChanges({
            PHAssetCreationRequest.forAsset().addResource(
              with: .photo, fileURL: URL(fileURLWithPath: path), options: nil)
          }) { saved, error in
            DispatchQueue.main.async {
              result(saved ? "saved" : FlutterError(
                code: "failed", message: error?.localizedDescription, details: nil))
            }
          }
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly, handler: save)
      }
    }
    if let healthRegistrar = registrar(forPlugin: "GymFeedHealthAvailability") {
      let channel = FlutterMethodChannel(name: "gymfeed/health_settings", binaryMessenger: healthRegistrar.messenger())
      channel.setMethodCallHandler { call, result in
        if call.method == "isAvailable" {
          result(HKHealthStore.isHealthDataAvailable())
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
