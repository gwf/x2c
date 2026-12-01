#include "file-store-platform.h"

#ifdef __EMSCRIPTEN__
#include <emscripten.h>
#include <stdlib.h>

EM_JS_DEPS(file_store_browser, "$UTF8ToString,$stringToUTF8,$lengthBytesUTF8");

EMSCRIPTEN_KEEPALIVE void *file_store_browser_text_allocate(size_t length) {
    return malloc(length);
}

EMSCRIPTEN_KEEPALIVE void file_store_browser_text_free(void *text) {
    free(text);
}

EM_JS(void, file_store_browser_request, (file_store_result *result, const char *operation,
    const char *space, const char *name, const char *expected,
    const void *bytes, size_t length, size_t limit), {
    let database = null;
    let settled = false;
    let transaction = null;
    let outcome = 'ok';
    let diagnostic = "";

    const finish = (status, message = "") => {
        if (settled) return;
        settled = true;
        if (database) database.close();
        database = null;
        stringToUTF8(status, Number(_file_store_result_status_buffer(result)), 16);
        stringToUTF8(message, Number(_file_store_result_message_buffer(result)), 256);
        // Completion may release result and every C buffer associated with it.
        _file_store_result_complete(result);
    };
    const errorStatus = error => {
        const statuses = {
            SecurityError: 'denied', NotAllowedError: 'denied',
            QuotaExceededError: 'quota', VersionError: 'unavail',
            NotFoundError: 'invalid', DataError: 'invalid',
            DataCloneError: 'invalid', TypeError: 'invalid',
            SyntaxError: 'invalid', RangeError: 'alloc-fail'
        };
        return statuses[error?.name] || 'io-fail';
    };
    const fail = error => {
        outcome = errorStatus(error);
        diagnostic = error?.message || 'The browser storage operation failed.';
        if (transaction) {
            try { transaction.abort(); }
            catch (_) { finish(outcome, diagnostic); }
        } else finish(outcome, diagnostic);
    };
    const copyText = (text, copy) => {
        const length = lengthBytesUTF8(text) + 1;
        const pointer = _file_store_browser_text_allocate(BigInt(length));
        if (!pointer) {
            outcome = 'alloc-fail';
            diagnostic = 'Could not allocate a storage result.';
            return false;
        }
        try {
            stringToUTF8(text, Number(pointer), length);
            return !!copy(pointer);
        } finally { _file_store_browser_text_free(pointer); }
    };
    const abortAllocation = () => {
        outcome = 'alloc-fail';
        diagnostic = 'Could not allocate a storage result.';
        transaction.abort();
    };
    const validRecord = value => value && typeof value.version === 'string' &&
        /^[0-9a-f]{32}$/.test(value.version) && value.bytes instanceof ArrayBuffer;

    try {
        if (typeof window === 'undefined' || typeof indexedDB === 'undefined') {
            finish('unavail', 'IndexedDB is unavailable in this environment.');
            return;
        }
        // Capture all input while the caller's buffers are still borrowed.
        const action = UTF8ToString(Number(operation));
        const namespace = UTF8ToString(Number(space));
        const key = name ? UTF8ToString(Number(name)) : null;
        const expectedVersion = expected ? UTF8ToString(Number(expected)) : null;
        const count = Number(length);
        const readLimit = Number(limit);
        const writing = action === 'create' || action === 'replace';
        const randomSource = writing ? globalThis.crypto : null;
        if (writing && typeof randomSource?.getRandomValues !== 'function') {
            finish('unavail', 'Secure random file versions are unavailable.');
            return;
        }
        const payload = writing ? HEAPU8.slice(Number(bytes), Number(bytes) + count).buffer : null;
        if (!['open', 'list', 'read', 'create', 'replace'].includes(action)) {
            finish('invalid', 'Unknown browser storage operation.');
            return;
        }
        const opening = indexedDB.open(namespace, 1);
        opening.onupgradeneeded = () => {
            if (settled) {
                opening.transaction.abort();
                return;
            }
            try {
                if (!opening.result.objectStoreNames.contains('files'))
                    opening.result.createObjectStore('files');
            } catch (error) {
                outcome = errorStatus(error);
                diagnostic = error?.message || 'Could not initialize browser storage.';
                opening.transaction.abort();
            }
        };
        opening.onerror = () => finish(
            outcome === 'ok' ? errorStatus(opening.error) : outcome,
            diagnostic || opening.error?.message);
        opening.onblocked = () => finish('busy', 'Another connection blocks the storage upgrade.');
        opening.onsuccess = () => {
            // An open request can succeed after its blocked notification completed us.
            if (settled) {
                opening.result.close();
                return;
            }
            database = opening.result;
            database.onversionchange = event => event.target.close();
            try {
                if (!database.objectStoreNames.contains('files')) {
                    finish('invalid', 'The database does not contain the file store.');
                    return;
                }
                transaction = database.transaction('files', writing ? 'readwrite' : 'readonly');
                transaction.oncomplete = () => finish(outcome, diagnostic);
                transaction.onabort = () => finish(
                    outcome === 'ok' ? errorStatus(transaction.error) : outcome,
                    diagnostic || transaction.error?.message || 'The storage transaction was aborted.');
                transaction.onerror = event => {
                    if (outcome === 'ok') {
                        const error = event.target.error || transaction.error;
                        outcome = errorStatus(error);
                        diagnostic = error?.message || 'The storage transaction failed.';
                    }
                    // Preserve the default abort behavior, then complete from onabort.
                };
                const store = transaction.objectStore('files');
                if (store.keyPath !== null || store.autoIncrement || store.indexNames.length) {
                    outcome = 'invalid';
                    diagnostic = 'The database has an incompatible file-store schema.';
                    return;
                }
                if (action === 'open') return;
                if (action === 'list') {
                    const listing = store.getAllKeys();
                    listing.onsuccess = () => {
                        try {
                            for (const entry of listing.result) {
                                if (typeof entry !== 'string' || !entry.isWellFormed() ||
                                    !entry || entry === '.' || entry === '..' || entry.includes(String.fromCharCode(0)) ||
                                    entry.includes('/') || entry.includes(String.fromCharCode(92))) {
                                    outcome = 'invalid';
                                    diagnostic = 'The database contains an invalid file name.';
                                    return;
                                }
                                if (!copyText(entry, pointer => _file_store_result_add_name(result, pointer))) {
                                    abortAllocation();
                                    return;
                                }
                            }
                        } catch (error) { fail(error); }
                    };
                    return;
                }
                // A cursor distinguishes an absent key from a stored undefined value.
                const lookup = store.openCursor(key);
                lookup.onsuccess = () => {
                    try {
                        const cursor = lookup.result;
                        if (action === 'create' && cursor) {
                            outcome = 'conflict';
                            return;
                        }
                        if (action !== 'create' && !cursor) {
                            outcome = action === 'read' ? 'not-found' : 'conflict';
                            return;
                        }
                        const current = cursor?.value;
                        if (cursor && !validRecord(current)) {
                            outcome = 'invalid';
                            diagnostic = 'The database contains an invalid file record.';
                            return;
                        }
                        if (action === 'read') {
                            if (current.bytes.byteLength > readLimit) {
                                outcome = 'large';
                                diagnostic = 'The file exceeds the requested read limit.';
                                return;
                            }
                            const destination = _file_store_result_allocate(result, BigInt(current.bytes.byteLength));
                            if (!destination || !copyText(current.version, pointer =>
                                    _file_store_result_token(result, pointer))) {
                                abortAllocation();
                                return;
                            }
                            HEAPU8.set(new Uint8Array(current.bytes), Number(destination));
                            return;
                        }
                        if (action === 'replace' && current.version !== expectedVersion) {
                            outcome = 'conflict';
                            return;
                        }
                        const random = randomSource.getRandomValues(new Uint8Array(16));
                        const version = Array.from(random, byte => byte.toString(16).padStart(2, '0')).join("");
                        if (!copyText(version, pointer => _file_store_result_token(result, pointer))) {
                            abortAllocation();
                            return;
                        }
                        store.put({version, bytes: payload}, key);
                    } catch (error) { fail(error); }
                };
            } catch (error) { fail(error); }
        };
    } catch (error) { fail(error); }
});

void file_store_browser_submit(file_store_result *result, const char *operation,
    const char *space, const char *name, const char *expected,
    const void *bytes, size_t length, size_t limit) {
    file_store_browser_request(result, operation, space, name, expected, bytes, length, limit);
}

#else

void file_store_browser_submit(file_store_result *result, const char *operation,
    const char *space, const char *name, const char *expected,
    const void *bytes, size_t length, size_t limit) {
    (void)operation;
    (void)space;
    (void)name;
    (void)expected;
    (void)bytes;
    (void)length;
    (void)limit;
    file_store_result_set(result, "unavail", "Browser storage requires a browser environment.");
    file_store_result_complete(result);
}

#endif
