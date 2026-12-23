import Flutter
import Foundation
// CocoaPods ships Yttrium as the YttriumWrapper pod; Swift Package Manager as the Yttrium package.
#if canImport(YttriumWrapper)
import YttriumWrapper
#else
import Yttrium
#endif

class WalletConnectPayClient {
    private static var walletConnectPayClient: WalletConnectPayJson?
    
    private static func handlePayError(_ error: Error, result: @escaping FlutterResult) {
        let mirror = Mirror(reflecting: error)
        var errorCode = "PayError"
        var message = error.localizedDescription
        
        if let child = mirror.children.first {
            if let label = child.label {
                errorCode = label
            }
            if let msg = child.value as? String {
                message = msg
            }
        }
        result(FlutterError(code: errorCode, message: message, details: nil))
    }
    
    static func initialize(params: Any?, result: @escaping FlutterResult) {
        guard let sdkConfig = params as? String else {
            result(FlutterError(code: "PayError", message: "Invalid init parameters: \(String(describing: params))", details: nil))
            return
        }
        
        do {
            walletConnectPayClient = try WalletConnectPayJson(sdkConfig: sdkConfig)
            result(true)
        } catch let e as ConfigError {
            switch e {
            case .MissingAuth:
                result(FlutterError(code: "MissingAuth", message: e.errorDescription ?? "Missing authentication", details: nil))
            }
        } catch {
            result(FlutterError(code: "PayError", message: error.localizedDescription, details: nil))
        }
    }
    
    static func getPaymentOptions(params: Any?, result: @escaping FlutterResult) {
        guard let requestJson = params as? String else {
            result(FlutterError(code: "PayError", message: "Invalid getPaymentOptions parameters: \(String(describing: params))", details: nil))
            return
        }
        
        guard let client = walletConnectPayClient else {
            result(FlutterError(code: "WalletConnectPayClient", message: "Client not initialized. Call initialize first.", details: nil))
            return
        }
        
        Task {
            do {
                let response = try await client.getPaymentOptions(requestJson: requestJson)
                result(response)
            } catch {
                handlePayError(error, result: result)
            }
        }
    }
    
    static func getRequiredPaymentActions(params: Any?, result: @escaping FlutterResult) {
        guard let requestJson = params as? String else {
            result(FlutterError(code: "PayError", message: "Invalid getRequiredPaymentActions parameters: \(String(describing: params))", details: nil))
            return
        }
        
        guard let client = walletConnectPayClient else {
            result(FlutterError(code: "WalletConnectPayClient", message: "Client not initialized. Call initialize first.", details: nil))
            return
        }
        
        Task {
            do {
                let response = try await client.getRequiredPaymentActions(requestJson: requestJson)
                result(response)
            } catch {
                handlePayError(error, result: result)
            }
        }
    }
    
    static func confirmPayment(params: Any?, result: @escaping FlutterResult) {
        guard let requestJson = params as? String else {
            result(FlutterError(code: "PayError", message: "Invalid confirmPayment parameters: \(String(describing: params))", details: nil))
            return
        }
        
        guard let client = walletConnectPayClient else {
            result(FlutterError(code: "WalletConnectPayClient", message: "Client not initialized. Call initialize first.", details: nil))
            return
        }
        
        Task {
            do {
                let response = try await client.confirmPayment(requestJson: requestJson)
                result(response)
            } catch {
                handlePayError(error, result: result)
            }
        }
    }
}
