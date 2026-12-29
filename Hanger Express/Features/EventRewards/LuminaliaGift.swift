import WebKit

struct LuminaliaGift {
    let name: String?
    let artwork: URL?

    init?(name: String?, image: String?) {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.name = (1...300).contains(trimmed.count) ? trimmed : nil
        if let image, image.utf8.count <= 2048, let url = URL(string: image),
           RSISecurityPolicy.isTrustedOrigin(url), url.path.hasPrefix("/i/"),
           url.query == nil, url.fragment == nil {
            artwork = url
        } else {
            artwork = nil
        }
        if self.name == nil && artwork == nil { return nil }
    }

    // Only inspect the already-revealed face. The number on the popup must
    // match the cover's position, even if another tooltip was still closing.
    static let script = #"""
    const binding = globalThis.calendarBinding;
    const valid = () => window === top && location.href === url && binding?.nonce === nonce &&
        binding.root.isConnected && binding === globalThis.calendarBinding;
    if (!valid() || binding.readingDetails) return null;
    const covers = binding.root.querySelectorAll('main.reward-card--cover');
    const cover = covers[day-1];
    if (covers.length !== count || !cover?.classList.contains('reward-card--redeemed')) return null;
    const group = cover.closest('.flippable-zoom');
    if (!group || group.querySelectorAll('main.reward-card--cover').length !== 1) return null;
    const face = group.querySelector('main.reward-card--secret.reward-card--redeemed');
    if (!face) return null;
    const popup = () => document.querySelector('#store-portal-root .FloatingTooltip__popover');
    const pause = () => new Promise(resolve => setTimeout(resolve, 50));
    const trigger = face.querySelector('.FloatingTooltip__trigger .WidgetTags__text');
    const result = {};
    binding.readingDetails = true;
    try {
        face.scrollIntoView({block:'center', behavior:'instant'});
        if (trigger && /^see details$/i.test(trigger.textContent.trim()) && !popup() &&
            !trigger.closest('a,button,form,.reward-card--cover')) {
            trigger.click();
            for (let n=0; n<10 && valid() && !popup(); n++) await pause();
            const tip = popup();
            const heading = tip?.querySelector('.FloatingTooltip__title')?.textContent.trim();
            const match = heading?.match(/^(.+?)\s+Day\s+(\d+)$/i);
            if (valid() && match && match[1].replace(/\s+/g, ' ').toLowerCase() === eventTitle.toLowerCase() &&
                Number(match[2]) === day) {
                result.name = tip.querySelector('.FloatingTooltip__description')?.innerText.trim().slice(0,301) || '';
                const close = tip.querySelector('button.FloatingTooltip__closeCta');
                if (close && !close.form && /^got it$/i.test(close.textContent.trim())) close.click();
                for (let n=0; n<8 && popup(); n++) await pause();
            }
        }
        const source = () => {
            const image = face.querySelector('.reward-card__image-wrapper img');
            return [image?.currentSrc, image?.src].find(s => s?.startsWith('https://')) || '';
        };
        for (let n=0; n<10 && valid() && !source(); n++) await pause();
        result.image = source().slice(0,2049);
        return valid() && face.isConnected && cover.classList.contains('reward-card--redeemed') ? result : null;
    } finally {
        binding.readingDetails = false;
    }
    """#
}
