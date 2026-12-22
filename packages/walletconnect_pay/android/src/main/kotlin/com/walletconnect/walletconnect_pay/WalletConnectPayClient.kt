package com.walletconnect.walletconnect_pay

import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import uniffi.yttrium_wcpay.PayJsonException

import uniffi.yttrium_wcpay.WalletConnectPayJson

class WalletConnectPayClient {
    companion object {
        private lateinit var walletConnectPayClient: WalletConnectPayJson

        private fun handlePayJsonException(e: PayJsonException, result: MethodChannel.Result) {
            val errorCode = e::class.simpleName ?: "PayError"
            result.error(errorCode, e.message, null)
        }

        fun initialize(params: Any?, result: MethodChannel.Result) {
            val sdkConfig = params as? String ?: return result.error("PayError", "Invalid init parameters: $params", null)

            try {
                walletConnectPayClient = WalletConnectPayJson(sdkConfig)
                result.success(true)
            } catch (e: PayJsonException) {
                handlePayJsonException(e, result)
            } catch (e: Exception) {
                result.error("PayError", e.message, null)
            }
        }

        fun getPaymentOptions(params: Any?, result: MethodChannel.Result) {
            val requestJson = params as? String ?: return result.error("PayError", "Invalid getPaymentOptions parameters: $params", null)

            CoroutineScope(Dispatchers.IO).launch {
                try {
                    val createPaymentResponse = walletConnectPayClient.getPaymentOptions(requestJson)
                    result.success(createPaymentResponse)
                } catch (e: PayJsonException) {
                    handlePayJsonException(e, result)
                } catch (e: Exception) {
                    result.error("PayError", e.message, null)
                }
            }

        }

        fun getRequiredPaymentActions(params: Any?, result: MethodChannel.Result) {
            val requestJson = params as? String ?: return result.error("PayError", "Invalid getRequiredPaymentActions parameters: $params", null)

            CoroutineScope(Dispatchers.IO).launch {
                try {
                    val createPaymentResponse = walletConnectPayClient.getRequiredPaymentActions(requestJson)
                    result.success(createPaymentResponse)
                } catch (e: PayJsonException) {
                    handlePayJsonException(e, result)
                } catch (e: Exception) {
                    result.error("PayError", e.message, null)
                }
            }

        }

        fun confirmPayment(params: Any?, result: MethodChannel.Result) {
            val requestJson = params as? String ?: return result.error("PayError", "Invalid confirmPayment parameters: $params", null)

            CoroutineScope(Dispatchers.IO).launch {
                try {
                    val createPaymentResponse = walletConnectPayClient.confirmPayment(requestJson)
                    result.success(createPaymentResponse)
                } catch (e: PayJsonException) {
                    handlePayJsonException(e, result)
                } catch (e: Exception) {
                    result.error("PayError", e.message, null)
                }
            }

        }
    }
}