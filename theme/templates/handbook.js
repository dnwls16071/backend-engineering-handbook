(() => {
    function initTopicFilters(topics) {
        const filters = topics.querySelector(".topic-filters");
        const cards = topics.querySelectorAll(".topic-card");
        const count = topics.querySelector(".topic-count");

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
    }

    function initServerMotion(hero) {
        const server = hero.querySelector(".handbook-server");
        const motion = matchMedia("(hover: hover) and (prefers-reduced-motion: no-preference)");
        hero.addEventListener("pointermove", event => {
            if (!motion.matches) return;
            const bounds = hero.getBoundingClientRect();
            const x = (event.clientX - bounds.left) / bounds.width - 0.5;
            const y = (event.clientY - bounds.top) / bounds.height - 0.5;
            server.style.transform = `perspective(900px) rotateX(${-y * 9}deg) rotateY(${x * 12}deg)`;
        });
        hero.addEventListener("pointerleave", () => server.style.removeProperty("transform"));
    }

    function initSearch(button) {
        const headerSearch = document.querySelector('.md-header label[for="__search"]');
        const toggle = document.getElementById('__search');

        if (headerSearch && toggle) {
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

    function initReadingProgress(bar) {
        const update = () => {
            const length = document.documentElement.scrollHeight - innerHeight;
            const progress = length > 0 ? Math.max(0, Math.min(1, scrollY / length)) : 0;
            bar.style.transform = "scaleX(" + progress + ")";
        };
        window.addEventListener("scroll", update, {passive: true});
        window.addEventListener("resize", update);
        new ResizeObserver(update).observe(document.body);
        update();
    }

    function initFigureZoom(dialog) {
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

        dialog.addEventListener("click", event => {
            if (event.target === dialog) dialog.close();
        });
        // Keep Material's keyboard shortcuts out of the modal.
        dialog.addEventListener("keydown", event => event.stopPropagation());
    }

    document.querySelectorAll(".topics").forEach(initTopicFilters);
    document.querySelectorAll(".handbook-hero").forEach(initServerMotion);
    document.querySelectorAll("[data-handbook-search]").forEach(initSearch);
    document.querySelectorAll(".reading-progress").forEach(initReadingProgress);
    document.querySelectorAll(".figure-dialog").forEach(initFigureZoom);
})();
