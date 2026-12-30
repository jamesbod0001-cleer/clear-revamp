// Flutterwave's checkout returns here (close_payment.html). Tells the app that opened the checkout how it went.
// A file, not inline script, because the site's Content-Security-Policy allows scripts only from files on the site.
const urlParams = new URLSearchParams(window.location.search);
let status = urlParams.get('status');

// Fallback: check response JSON parameter if status isn't directly in query
if (!status) {
    const responseParam = urlParams.get('response');
    if (responseParam) {
        try {
            const parsed = JSON.parse(responseParam);
            status = parsed.status;
        } catch (e) {}
    }
}
status = (status || '').toLowerCase();

// Method 1: Post Message (For desktop popup windows)
if (window.opener) {
    try {
        window.opener.postMessage({ type: "payment_status", status: status }, window.location.origin);
    } catch (e) {}
}

// Method 2: Local Storage Fallback
try {
    const payload = JSON.stringify({ status: status, time: Date.now() });
    localStorage.setItem("flutterwave_payment_status", payload);
    setTimeout(() => localStorage.removeItem("flutterwave_payment_status"), 500);
} catch (e) {}

// Try closing popup window if allowed
try {
    window.close();
} catch (e) {}

window.addEventListener('DOMContentLoaded', () => {
    const iconEl = document.getElementById('status-icon');
    const titleEl = document.getElementById('status-title');
    const msgEl = document.getElementById('status-msg');

    if (status === 'successful' || status === 'completed') {
        if (iconEl) iconEl.textContent = '✅';
        if (titleEl) titleEl.textContent = 'Payment Successful';
        if (msgEl) msgEl.textContent = 'Please return to the Cleer app to view your agreement.';
    } else if (status === 'cancelled') {
        if (iconEl) iconEl.textContent = '❌';
        if (titleEl) titleEl.textContent = 'Payment Cancelled';
        if (msgEl) msgEl.textContent = 'Please return to the Cleer app and tap "Cancel & Try Again".';
    } else if (status === 'failed') {
        if (iconEl) iconEl.textContent = '⚠️';
        if (titleEl) titleEl.textContent = 'Payment Failed';
        if (msgEl) msgEl.textContent = 'Please return to the Cleer app and tap "Cancel & Try Again".';
    } else {
        if (iconEl) iconEl.textContent = '🔄';
        if (titleEl) titleEl.textContent = 'Payment Processed';
        if (msgEl) msgEl.textContent = 'Please return to the Cleer app to continue.';
    }
});
