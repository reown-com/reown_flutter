import UIKit
import Flutter
import CoinbaseWalletSDK

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {

    private static let EVENTS_CHANNEL = "com.walletconnect.flutterdapp/events"
    private static let METHODS_CHANNEL = "com.walletconnect.flutterdapp/methods"

    private var eventsChannel: FlutterEventChannel?
    private var methodsChannel: FlutterMethodChannel?
    var initialLink: String?

    private let linkStreamHandler = LinkStreamHandler()
    private lazy var deepLinkSceneHandler = DeepLinkSceneHandler(appDelegate: self)

    // Apps built with the iOS 27 SDK must use the UIScene lifecycle
    // (UIApplicationSceneManifest in Info.plist), so the Flutter engine is
    // created by the scene's storyboard and set up here instead of in
    // application(_:didFinishLaunchingWithOptions:).
    func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
        GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

        let messenger = engineBridge.applicationRegistrar.messenger()
        eventsChannel = FlutterEventChannel(name: AppDelegate.EVENTS_CHANNEL, binaryMessenger: messenger)
        eventsChannel?.setStreamHandler(linkStreamHandler)
        methodsChannel = FlutterMethodChannel(name: AppDelegate.METHODS_CHANNEL, binaryMessenger: messenger)
        methodsChannel?.setMethodCallHandler({ [weak self] (call: FlutterMethodCall, result: FlutterResult) -> Void in
            if (call.method == "initialLink") {
                if let link = self?.initialLink {
                    let handled = self?.linkStreamHandler.handleLink(link)
                    if (handled == true) {
                        self?.initialLink = nil
                    }
                }
            }
        })

        engineBridge.pluginRegistry
            .registrar(forPlugin: "DeepLinkSceneHandler")?
            .addSceneDelegate(deepLinkSceneHandler)
    }

    // With UIScene, deep links and universal links arrive through the scene
    // (see DeepLinkSceneHandler), not application(_:open:options:).
    func handleLaunchLink(_ url: URL) {
        self.initialLink = url.absoluteString
    }

    func handleLink(_ url: URL) -> Bool {
        if handleCoinbaseResponse(url) {
            return true
        }
        return linkStreamHandler.handleLink(url.absoluteString)
    }

    func handleCoinbaseResponse(_ url: URL) -> Bool {
        guard CoinbaseWalletSDK.isConfigured == true else { return false }
        return (try? CoinbaseWalletSDK.shared.handleResponse(url)) == true
    }

    func handleIncomingUniversalLink(userActivity: NSUserActivity) {
        if let url = userActivity.webpageURL {
            // Handle the URL, navigate to appropriate screen
            print("App launched with Universal Link: \(url.absoluteString)")
            let handled = linkStreamHandler.handleLink(url.absoluteString)
            if (!handled){
                self.initialLink = url.absoluteString
            }
        }
    }
}

class DeepLinkSceneHandler: NSObject, FlutterSceneLifeCycleDelegate {
    private unowned let appDelegate: AppDelegate

    init(appDelegate: AppDelegate) {
        self.appDelegate = appDelegate
    }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
        if let url = connectionOptions?.urlContexts.first?.url {
            appDelegate.handleLaunchLink(url)
        }
        if let userActivity = connectionOptions?.userActivities.first(where: { $0.activityType == NSUserActivityTypeBrowsingWeb }) {
            appDelegate.handleIncomingUniversalLink(userActivity: userActivity)
        }
        // Let other plugins see the connection options too.
        return false
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
        guard let url = URLContexts.first?.url else { return false }
        return appDelegate.handleLink(url)
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) -> Bool {
        if let url = userActivity.webpageURL, appDelegate.handleCoinbaseResponse(url) {
            return true
        }
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb else { return false }
        appDelegate.handleIncomingUniversalLink(userActivity: userActivity)
        return true
    }
}

class LinkStreamHandler: NSObject, FlutterStreamHandler {
    var eventSink: FlutterEventSink?
    var queuedLinks = [String]()
    
    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        queuedLinks.forEach({ events($0) })
        queuedLinks.removeAll()
        return nil
    }
    
    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        return nil
    }
    
    func handleLink(_ link: String) -> Bool {
        guard let eventSink = eventSink else {
            queuedLinks.append(link)
            return false
        }
        eventSink(link)
        return true
    }
}
