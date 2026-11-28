import Foundation

nonisolated struct RSIBuybackUpgradeQuote: Decodable {
    let accessDenied: Bool
    let amount: Int64?
    let currencyCode: String?
    let exponent: Int?
    let items: [String]
    let outcome: Outcome

    enum Outcome: String, Decodable {
        case quoted, authentication, missingUpgradeIDs, context, transport, response, pricingContext, price
    }

    func pledgeDetails() throws -> BuybackPledgeDetails {
        if accessDenied { throw LiveHangarRepositoryError.sessionExpired }
        let price: BuybackPledgeDetails.Price?
        if let amount, amount > 0,
           let currencyCode, currencyCode.range(of: #"^[A-Z]{3}$"#, options: .regularExpression) != nil,
           let exponent, (0...4).contains(exponent) {
            price = .init(amount: Decimal(amount) / pow(Decimal(10), exponent), currencyCode: currencyCode)
        } else {
            price = nil
        }
        return BuybackPledgeDetails(price: price, ships: [], items: items, description: nil)
    }

    // The RSI upgrade dialog initializes a pledge-specific context before
    // querying price. This script never calls addToCart or a cart endpoint.
    static let script = #"""
    const timer = new AbortController();
    const timeout = setTimeout(() => timer.abort(), 15000);
    const headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'X-Requested-With': 'XMLHttpRequest',
      'Accept-Language': document.documentElement.lang || 'en'
    };
    const csrf = document.querySelector('meta[name="csrf-token"]')?.content;
    if (csrf) headers['X-CSRF-TOKEN'] = csrf;
    const cookie = (name) => document.cookie.split('; ').find(value =>
      value.slice(0, value.indexOf('=')).toLowerCase() === name)?.split('=').slice(1).join('=');
    const token = cookie('rsi-token') || nativeRsiToken;
    const device = cookie('_rsi_device') || nativeRsiDevice;
    if (token) headers['x-rsi-token'] = token;
    if (device) headers['x-rsi-device'] = device;

    const unavailable = (outcome) => ({ accessDenied: false, items: [], outcome });
    const denied = { accessDenied: true, items: [], outcome: 'authentication' };
    const post = (path, body) => fetch(new URL(path, location.origin), {
      method: 'POST', credentials: 'same-origin', redirect: 'error', cache: 'no-store',
      headers, body: JSON.stringify(body), signal: timer.signal
    });
    const readJSON = async (response) => {
      if (!response.body) throw new Error('Empty RSI response');
      const reader = response.body.getReader();
      const decoder = new TextDecoder();
      let size = 0;
      let text = '';
      try {
        while (true) {
          const { done, value } = await reader.read();
          if (done) return JSON.parse(text + decoder.decode());
          size += value.byteLength;
          if (size > 262144) throw new Error('RSI response is too large');
          text += decoder.decode(value, { stream: true });
        }
      } finally {
        await reader.cancel().catch(() => {});
      }
    };

    const integer = (value) => {
      const number = typeof value === 'string' && /^\d+$/.test(value) ? Number(value) : value;
      return Number.isSafeInteger(number) ? number : null;
    };
    const row = Array.from(document.querySelectorAll('article.pledge [data-pledgeid]'))
      .find(button => integer(button.getAttribute('data-pledgeid')) === pledgeID &&
        ['data-fromshipid', 'data-toshipid', 'data-toskuid'].every(name => integer(button.getAttribute(name)) > 0));
    const sourceID = row ? integer(row.getAttribute('data-fromshipid')) : fromID;
    const targetID = row ? integer(row.getAttribute('data-toshipid')) : toShipID;
    const targetSKU = row ? integer(row.getAttribute('data-toskuid')) : skuID;
    const operations = [
      { operationName: 'initShipUpgrade', query: `query initShipUpgrade {
        app { mode isAnonymous pricing { currencyCode exponent } }
      }`, variables: {} },
      { operationName: 'getPrice', query: `query getPrice($from: Int!, $to: Int!) {
        price(from: $from, to: $to) { amount }
      }`, variables: { from: sourceID, to: targetSKU } },
      { operationName: 'getShipDetails', query: `query getShipDetails($id: Int!, $fromShipId: Int) {
        ship(id: $id, from: $fromShipId) { id skus { id items { title } } }
      }`, variables: { id: targetID, fromShipId: sourceID } }
    ];

    try {
      if (/access denied/i.test(document.title) || /\/account\/(?:login|signin)/i.test(location.pathname)) {
        return denied;
      }
      if (![pledgeID, sourceID, targetID, targetSKU].every(value => Number.isSafeInteger(value) && value > 0)) {
        return unavailable('missingUpgradeIDs');
      }
      const auth = await post('/api/account/v2/setAuthToken', {});
      if (!auth.ok) return auth.status === 401 ? denied : unavailable('authentication');

      const context = await post('/api/ship-upgrades/setContextToken', {
        pledgeId: pledgeID, fromShipId: sourceID, toShipId: targetID, toSkuId: targetSKU
      });
      if (!context.ok) return context.status === 401 ? denied : unavailable('context');
      if (context.status !== 204) {
        const { success } = await readJSON(context);
        if (success != null && success !== 1 && success !== true && success !== '1') {
          return unavailable('context');
        }
      }

      const endpoints = ['/pledge-store/api/upgrade/v2/graphql', '/pledge-store/api/upgrade/graphql'];
      const apiURL = row?.getAttribute('data-apiurl');
      if (apiURL) {
        const url = URL.parse(apiURL, location.origin);
        const basePath = url?.pathname.replace(/\/$/, '') ?? '';
        const path = basePath.endsWith('/graphql') ? basePath : basePath + '/graphql';
        if (url?.origin === location.origin && endpoints.includes(path)) {
          endpoints.splice(endpoints.indexOf(path), 1);
          endpoints.unshift(path);
        }
      }

      let result = unavailable('response');
      for (const path of endpoints) {
        const response = await post(path, operations);
        if (response.status === 401) return denied;
        if (response.status === 403 || response.status === 429) return unavailable('transport');

        let envelopes;
        if ([400, 415, 422].includes(response.status)) {
          // Some versions accept only a single operation per request.
          envelopes = await Promise.all(operations.map(async (operation) => {
            const single = await post(path, operation);
            return single.ok ? await readJSON(single).catch(() => null) : null;
          }));
        } else {
          if (!response.ok) continue;
          const payload = await readJSON(response).catch(() => null);
          if (!Array.isArray(payload)) continue;
          envelopes = payload;
        }

        const app = envelopes[0]?.data?.app;
        if (app?.mode !== 'buyback' || app.isAnonymous === true) {
          result = unavailable('pricingContext');
          continue;
        }
        const ship = envelopes[2]?.data?.ship;
        const sku = integer(ship?.id) === targetID && Array.isArray(ship.skus)
          ? ship.skus.find(entry => integer(entry?.id) === targetSKU) : null;
        const items = Array.isArray(sku?.items) ? sku.items.slice(0, 100)
          .map(item => typeof item?.title === 'string' ? item.title.trim().slice(0, 512) : '')
          .filter(Boolean) : [];

        // The scoped price operation identifies the SKU directly. An optional
        // contents failure must never discard that independent quote.
        const amount = integer(envelopes[1]?.data?.price?.amount);
        const rawCurrency = app.pricing?.currencyCode;
        const currencyCode = typeof rawCurrency === 'string' ? rawCurrency.toUpperCase() : null;
        const exponent = integer(app.pricing?.exponent);
        const quoted = amount > 0 && /^[A-Z]{3}$/.test(currencyCode ?? '') && exponent != null && exponent >= 0 && exponent <= 4;
        return { accessDenied: false, items, amount: quoted ? amount : null,
          currencyCode, exponent, outcome: quoted ? 'quoted' : 'price' };
      }
      return result;
    } catch {
      return unavailable('response');
    } finally {
      clearTimeout(timeout);
    }
    """#
}
