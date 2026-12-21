import Foundation

/// Readable status for the automatic overlay. Raw, sanitized diagnostics remain copyable.
nonisolated enum CheckoutAutomationPresentation {
    static func statusKey(for message: String) -> String {
        let text = message.lowercased()
        // Failures must win over successful-stage keywords in the same diagnostic.
        if text.contains("duplicate") || text.contains("exceeds expected") {
            if text.contains("stopping") || text.contains("could not safely") {
                return "Checkout paused because the cart total is higher than expected. Review the cart before paying."
            }
            return "Checking duplicate cart items before applying store credit."
        }
        if text.contains("stopped before confirmation") {
            return "Checkout assistance stopped before confirmation. Review your RSI cart and orders before retrying."
        }
        if text.contains("injection failed") {
            return "Unable to start checkout assistance. You can continue on the RSI page."
        }
        if text.contains("failed") || text.contains("did not confirm") || text.contains("without a confirmation slug") {
            return "RSI has not confirmed this checkout step. Checking the page controls."
        }
        if text.contains("confirmation page reached") || text.contains("opening rsi confirmation") {
            return "The RSI confirmation page is ready. Review the order before paying."
        }
        if text.contains("did not require a browser confirmation") {
            return "RSI completed cart validation. Review your RSI orders to confirm the result."
        }
        if text.contains("disclaimer") {
            return "Checking the checkout acknowledgement."
        }
        if text.contains("store credit") || text.contains("credit update") {
            return "Checking and applying the selected store credit."
        }
        if text.contains("address") {
            return "Checking the saved billing and shipping addresses."
        }
        if text.contains("recaptcha") || text.contains("validation") {
            return "Waiting for RSI checkout verification."
        }
        if text.contains("clicking") || text.contains("cart action") || text.contains("continue button") || text.contains("movenext") {
            return "Checking the next available checkout step."
        }
        if text.contains("starting") || text.contains("started") || text.contains("injecting") {
            return "Preparing checkout assistance."
        }
        return "Checkout assistance status updated. Copy the logs for technical details."
    }
}
