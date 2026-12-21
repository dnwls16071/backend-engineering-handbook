if (document.querySelector(".handbook-home")) {
    const filters = document.querySelector(".topic-filters");
    const cards = document.querySelectorAll(".topic-card");
    const count = document.querySelector(".topic-count");

    filters.hidden = false;
    filters.addEventListener("click", event => {
        const choice = event.target.closest("button");
        if (!choice || choice.getAttribute("aria-pressed") === "true") return;

        filters.querySelector('[aria-pressed="true"]').setAttribute("aria-pressed", "false");
        choice.setAttribute("aria-pressed", "true");
        let total = 0;
        for (const card of cards) {
            card.hidden = !!choice.value && card.dataset.group !== choice.value;
            if (!card.hidden) total += Number(card.dataset.count);
        }
        count.textContent = total.toLocaleString("ko-KR") + "개 문서";
    });

    for (const card of cards) {
        const dialog = document.getElementById(card.getAttribute("aria-controls"));
        card.addEventListener("click", () => dialog.showModal());
    }

    const button = document.querySelector('[data-handbook-search]');
    const headerSearch = document.querySelector('.md-header label[for="__search"]');
    const toggle = document.getElementById('__search');

    if (button && headerSearch && toggle) {
        let openedFromHome = false;
        button.hidden = false;
        button.addEventListener('click', () => {
            openedFromHome = true;
            headerSearch.click();
        });
        toggle.addEventListener('change', () => {
            if (toggle.checked || !openedFromHome) return;
            openedFromHome = false;
            requestAnimationFrame(() => {
                if (!toggle.checked && document.activeElement === document.body) button.focus();
            });
        });
    }
}

if (document.querySelector(".reading-progress")) {
    const bar = document.querySelector(".reading-progress");
    const update = () => {
        const length = document.documentElement.scrollHeight - innerHeight;
        const progress = length > 0 ? Math.max(0, Math.min(1, scrollY / length)) : 0;
        bar.style.transform = "scaleX(" + progress + ")";
    };
    window.addEventListener("scroll", update, {passive: true});
    window.addEventListener("resize", update);
    new ResizeObserver(update).observe(document.body);
    update();

    const dialog = document.querySelector(".figure-dialog");
    const viewport = dialog.querySelector("div");
    for (const image of document.querySelectorAll(".md-typeset p > img:only-child")) {
        if (image.parentElement.textContent.trim()) continue;
        const button = document.createElement("button");
        button.type = "button";
        button.className = "figure-zoom";
        button.setAttribute("aria-label", "이미지 확대 " + image.alt);
        button.setAttribute("aria-haspopup", "dialog");
        image.replaceWith(button);
        button.append(image);
        button.addEventListener("click", () => {
            viewport.replaceChildren(image.cloneNode());
            dialog.showModal();
            viewport.scrollTo(0, 0);
        });
    }
}

for (const dialog of document.querySelectorAll(".topic-dialog, .figure-dialog")) {
    dialog.addEventListener("click", event => {
        if (event.target === dialog) dialog.close();
    });
    // Keep Material's keyboard shortcuts out of the modal.
    dialog.addEventListener("keydown", event => event.stopPropagation());
}
