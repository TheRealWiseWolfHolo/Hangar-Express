import Foundation

nonisolated struct RSIAccountDashboard: Decodable {
    let accessDenied: Bool
    let handle: String?
    let displayName: String?
    let avatarURL: URL?
    let organizationName: String?
    let didReadOrganization: Bool
    let storeCreditMinorUnits: String?
    let storeCreditText: String?

    var organization: AccountOrganization? {
        organizationName.map { AccountOrganization(name: $0, rank: nil) }
    }

    var storeCreditUSD: Decimal? {
        storeCreditMinorUnits.flatMap(RSIStoreCreditParser.parseStructuredMinorUnits)
            ?? storeCreditText.flatMap(RSIStoreCreditParser.parseCurrencyText)
    }

    static let script = #"""
    const normalize = value => typeof value === 'string' ? value.replace(/\s+/g, ' ').trim() : '';
    const cleanName = value => {
      const name = normalize(value);
      return name.length <= 160 && !name.includes('@') ? name : '';
    };
    const cleanHandle = value => /^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/.test(normalize(value)) ? normalize(value) : '';
    const urlFor = value => value ? URL.parse(value, location.href) : null;
    const pathPart = (href, kind) => {
      const url = urlFor(href);
      if (url?.origin !== location.origin) return '';
      const match = url.pathname.match(new RegExp('^/(?:en/)?' + kind + '/([A-Za-z0-9._-]+)/?$', 'i'));
      return match?.[1] || '';
    };
    const avatar = value => {
      const url = urlFor(value);
      return url?.protocol === 'https:' && !url.username && !url.password && url.href.length <= 2048 ? url.href : null;
    };
    const denied = () => /access denied|restricted area|authorized personnel only/i.test(document.title)
      || /^(?:\/en)?\/(?:account\/)?(?:login|signin)(?:\/|$)/i.test(location.pathname)
      || !!document.querySelector('main input[type="password"]');

    const readCard = () => {
      const card = document.querySelector('.accountDashboard__userSummary .accountUserSummary, .accountUserSummary');
      const dossier = card?.querySelector('.accountUserSummary__actions a[href*="/citizens/"]');
      const handle = cleanHandle(pathPart(dossier?.getAttribute('href'), 'citizens'))
        || cleanHandle(normalize(card?.querySelector('.accountUserSummary__identity .a-handleName')?.textContent).replace(/^@\s*/, ''));
      if (!handle) return {};

      const badges = card.querySelector('.accountUserSummary__badges');
      const organizationLinks = [...(badges?.querySelectorAll('a[href]') ?? [])]
        .filter(link => pathPart(link.getAttribute('href'), 'orgs'));
      const link = organizationLinks[0];
      const organizationName = cleanName(link?.getAttribute('title'))
        || cleanName(link?.querySelector('img')?.getAttribute('alt'))
        || cleanName(link?.textContent);
      const balance = normalize(card.innerText).match(/\bSTORE(?: CREDIT)?\s*\$\s*([0-9,]+(?:\.[0-9]{2})?)\s*USD\b/i);
      return {
        handle,
        displayName: cleanName(card.querySelector('.accountUserSummary__identity-displayName')?.textContent),
        avatarURL: avatar(card.querySelector('img.orion-c-avatar__image')?.getAttribute('src')),
        organizationName,
        didReadOrganization: !!organizationName || (!!badges && !link),
        storeCreditText: balance?.[1]
      };
    };

    const requestAccount = async () => {
      const csrf = document.querySelector('meta[name="csrf-token"]')?.content;
      const headers = { 'Content-Type': 'application/json', 'Accept': 'application/json' };
      if (csrf) headers['X-CSRF-TOKEN'] = csrf;
      const query = `query HangarExpressAccountDashboard {
        accountDashboard {
          account {
            nickname displayname avatar
            featuredBadges { href image { title alt } }
            creditsData { label currency value variant }
          }
        }
      }`;
      const response = await fetch(new URL('/graphql', location.origin), {
        method: 'POST', credentials: 'same-origin', redirect: 'error', cache: 'no-store',
        headers, body: JSON.stringify({ operationName: 'HangarExpressAccountDashboard', query, variables: {} }),
        signal: AbortSignal.timeout(3500)
      });
      if (response.status === 401) return { accessDenied: true };
      if (!response.ok || !response.body) return {};
      const reader = response.body.getReader();
      const decoder = new TextDecoder();
      let size = 0;
      let body = '';
      try {
        while (true) {
          const { value, done } = await reader.read();
          if (done) break;
          size += value.byteLength;
          if (size > 131072) return {};
          body += decoder.decode(value, { stream: true });
        }
      } finally {
        await reader.cancel().catch(() => {});
      }

      const account = JSON.parse(body + decoder.decode())?.data?.accountDashboard?.account;
      const handle = cleanHandle(account?.nickname);
      if (!handle) return {};
      const badges = Array.isArray(account.featuredBadges) ? account.featuredBadges : null;
      const org = badges?.find(badge => pathPart(badge?.href, 'orgs'));
      const organizationName = cleanName(org?.image?.title) || cleanName(org?.image?.alt);
      const credits = Array.isArray(account.creditsData) ? account.creditsData : [];
      const credit = credits.find(entry => entry?.currency === 'USD' &&
        (/store/i.test(entry.label || '') || /store/i.test(entry.variant || '')))
        ?? credits.find(entry => entry?.currency === 'USD');
      return {
        handle,
        displayName: cleanName(account.displayname),
        avatarURL: avatar(account.avatar),
        organizationName,
        didReadOrganization: !!organizationName || (badges !== null && !org),
        storeCreditMinorUnits: Number.isSafeInteger(credit?.value) ? String(credit.value) : null
      };
    };

    if (denied()) return { accessDenied: true, didReadOrganization: false };
    if (!/^\/en\/account\/dashboard\/?$/.test(location.pathname)) {
      return { accessDenied: false, didReadOrganization: false };
    }
    let card = readCard();
    let account = {};
    if (!card.handle || !card.didReadOrganization || !card.storeCreditText || !card.displayName) {
      account = await requestAccount().catch(() => ({}));
      card = readCard();
    }
    if (!card.handle && !account.handle && !account.accessDenied) {
      const deadline = Date.now() + 3000;
      while (!card.handle && !denied() && Date.now() < deadline) {
        await new Promise(resolve => setTimeout(resolve, 100));
        card = readCard();
      }
    }
    // Never combine fields if page hydration and the request disagree on the account.
    if (card.handle && account.handle && card.handle.toLowerCase() !== account.handle.toLowerCase()) account = {};
    const org = card.didReadOrganization ? card : account;
    return {
      accessDenied: !card.handle && (denied() || account.accessDenied === true),
      handle: card.handle || account.handle || null,
      displayName: card.displayName || account.displayName || null,
      avatarURL: card.avatarURL || account.avatarURL || null,
      organizationName: org.organizationName || null,
      didReadOrganization: org.didReadOrganization === true,
      storeCreditMinorUnits: account.storeCreditMinorUnits || null,
      storeCreditText: card.storeCreditText || null
    };
    """#
}
