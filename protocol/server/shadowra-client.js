/*!
 * shadowra-client.js — browser client for the shadowra:// protocol
 *
 * Drop into any website to enable shadowra:// links and the JS API.
 *
 * Quick start:
 *   <script src="https://your-server/shadowra-client.js"
 *           data-gateway="https://your-server/gateway"></script>
 *
 *   <a href="shadowra://shadowra.de/app/dashboard">Open Dashboard</a>
 *   <a href="shadowra://shadowra.de/api/users/42">Fetch user 42</a>
 *   <a href="shadowra://shadowra.de/stream/events?channel=main">Live feed</a>
 *
 * JS API:
 *   shadowra.resolve('shadowra://shadowra.de/api/status')
 *     .then(r => console.log(r.data));
 *
 * Custom events (bubble from the clicked <a> or document):
 *   shadowra:data    — api / node / mesh response  { type, url, status, data }
 *   shadowra:stream  — WebSocket endpoint ready     { type, url }
 *   shadowra:error   — resolution failed            { uri, message }
 */
(function (global, doc) {
    'use strict';

    // Gateway URL — set via data-gateway on the <script> tag, or override with
    // window.SHADOWRA_GATEWAY before this script loads.
    var script  = doc.currentScript;
    var GATEWAY = global.SHADOWRA_GATEWAY
        || (script && script.dataset.gateway)
        || '/gateway';

    // -------------------------------------------------------------------------
    // resolve(uri [, options]) → Promise<object>
    //   Calls the gateway and returns the parsed JSON response.
    //   options.token — optional Bearer token to forward
    // -------------------------------------------------------------------------
    function resolve(uri, options) {
        var opts    = options || {};
        var url     = GATEWAY + '?uri=' + encodeURIComponent(uri);
        var headers = {};
        if (opts.token) {
            headers['Authorization'] = 'Bearer ' + opts.token;
        }
        return fetch(url, { headers: headers }).then(function (res) {
            return res.json().then(function (body) {
                if (!res.ok) {
                    throw new Error(body.error || 'shadowra gateway error ' + res.status);
                }
                return body;
            });
        });
    }

    // -------------------------------------------------------------------------
    // handle(data [, sourceElement])
    //   Acts on a resolved gateway response.
    //   Called automatically on link clicks; also available for manual use.
    // -------------------------------------------------------------------------
    function handle(data, el) {
        switch (data.type) {
            case 'redirect':
                global.location.href = data.url;
                break;

            case 'file':
                var a = doc.createElement('a');
                a.href = data.url;
                a.download = '';
                a.style.display = 'none';
                doc.body.appendChild(a);
                a.click();
                doc.body.removeChild(a);
                break;

            case 'stream':
                // Expose the WebSocket URL; page handles actual connection
                dispatch(el || doc, 'shadowra:stream', data);
                break;

            default:
                // api, node, mesh — emit data event
                dispatch(el || doc, 'shadowra:data', data);
                break;
        }
    }

    function dispatch(target, name, detail) {
        target.dispatchEvent(
            new CustomEvent(name, { detail: detail, bubbles: true, composed: true })
        );
    }

    // -------------------------------------------------------------------------
    // Auto-intercept clicks on  <a href="shadowra://...">
    // -------------------------------------------------------------------------
    doc.addEventListener('click', function (e) {
        var anchor = e.target.closest
            ? e.target.closest('a[href^="shadowra://"]')
            : null;
        if (!anchor) return;
        e.preventDefault();

        var uri = anchor.getAttribute('href');
        anchor.setAttribute('aria-busy', 'true');

        resolve(uri)
            .then(function (data) { handle(data, anchor); })
            .catch(function (err) {
                console.error('[shadowra]', err.message);
                dispatch(anchor, 'shadowra:error', { uri: uri, message: err.message });
            })
            .finally(function () { anchor.removeAttribute('aria-busy'); });
    });

    // -------------------------------------------------------------------------
    // Public API
    // -------------------------------------------------------------------------
    global.shadowra = {
        resolve: resolve,
        handle:  handle,
    };

})(window, document);
