// Reuse the theme's search panel. Fetch the index only on the first search.
const searchURL = new URL('search.json', document.currentScript.src)
const input = document.querySelector('#search')
const panel = document.querySelector('.search-content')
const summary = document.querySelector('#search-status')
const results = document.querySelector('#results')
const hint = summary.textContent
let index, timer
let revision = 0

const normalize = text => text.normalize('NFC').toLowerCase()

function getNotes() {
    index ??= loadIndex().catch(error => {
        index = undefined
        throw error
    })
    return index
}

async function loadIndex() {
    const response = await fetch(searchURL)
    if (!response.ok) throw new Error(response.statusText)
    const notes = await response.json()
    return notes.map(note => ({
        ...note,
        heading: normalize(note.title),
        path: normalize(note.folders.join(' ')),
        body: normalize(note.text)
    }))
}

function showMatches(notes, terms) {
    const matches = []
    for (const note of notes) {
        let score = 0
        for (const term of terms) {
            if (note.heading.includes(term)) score += 4
            else if (note.path.includes(term)) score += 3
            else if (note.body.includes(term)) score += 1
            else {
                score = -1;
                break
            }
        }
        if (score >= 0) matches.push({note, score})
    }
    matches.sort((a, b) => b.score - a.score)
    summary.textContent = matches.length
        ? '검색 결과 ' + matches.length.toLocaleString('ko-KR') + '개'
        : '일치하는 문서가 없습니다. 검색어를 바꾸거나 카테고리 범위를 넓혀 보세요.'
    const more = document.createElement('button')
    more.className = 'btn btn--inverse'
    more.textContent = '더 보기'

    function appendPage() {
        more.remove()
        for (const {note} of matches.splice(0, 20)) {
            const article = document.createElement('article')
            article.className = 'archive__item'
            const path = document.createElement('div')
            path.className = 'result-path'
            path.textContent = note.folders.join(' › ')
            const title = document.createElement('h2')
            title.className = 'archive__item-title'
            const link = document.createElement('a')
            link.href = note.url
            link.textContent = note.title
            title.append(link)
            const excerpt = document.createElement('p')
            excerpt.className = 'archive__item-excerpt'
            const keyword = terms.find(term => !note.path.includes(term) && note.body.includes(term))
            const start = keyword ? Math.max(0, note.body.indexOf(keyword) - 40) : 0
            excerpt.textContent = (start ? '…' : '') + note.text.slice(start, start + 150)
                + (note.text.length > start + 150 ? '…' : '')
            article.append(path, title, excerpt)
            results.append(article)
        }
        if (matches.length) results.append(more)
    }

    more.onclick = appendPage
    appendPage()
}

function search(delay = 0) {
    const current = ++revision
    clearTimeout(timer)
    results.replaceChildren()
    const terms = normalize(input.value).split(/[\s/›]+/).filter(Boolean)
    if (!terms.length) {
        summary.textContent = hint
        return
    }
    summary.textContent = '검색 중…'
    timer = setTimeout(async () => {
        try {
            const notes = await getNotes()
            if (current === revision) showMatches(notes, terms)
        } catch {
            if (current === revision) summary.textContent = '문서를 불러오지 못했습니다. 다시 시도해 주세요.'
        }
    }, delay)
}

input.addEventListener('input', () => search(160))
input.form.addEventListener('submit', event => {
    event.preventDefault()
    search()
})

// Closing the global search returns to the current category without changing its filters.
new MutationObserver(() => {
    if (!panel.classList.contains('is--visible')) {
        input.value = ''
        search()
    }
}).observe(panel, {attributes: true, attributeFilter: ['class']})

function setupCategory(form) {
    const query = form.querySelector('input')
    const filters = form.querySelector('#search-filters')
    const status = document.querySelector('#category-status')
    const rows = [...document.querySelectorAll('.category-documents li')].map(element => ({
        element,
        folders: JSON.parse(element.dataset.folders),
        url: element.querySelector('a').getAttribute('href')
    }))
    let branch = rows
    let request = 0
    let debounce

    // The list and its folder hierarchy are static. Only a text search needs the full index.
    function selectBranch() {
        branch = rows
        let depth = 0
        for (const select of filters.children) {
            if (!select.value) return
            branch = branch.filter(row => row.folders[depth] === select.value)
            depth++
        }
        const names = [...new Set(branch.map(row => row.folders[depth]).filter(Boolean))]
        if (!names.length) return
        const select = document.createElement('select')
        const label = depth === 0 ? '하위 주제' : '세부 주제'
        select.setAttribute('aria-label', label)
        select.add(new Option('전체 ' + label, ''))
        for (const name of names) select.add(new Option(name, name))
        filters.append(select)
    }

    function render(visible) {
        for (const row of rows) row.element.hidden = !visible.has(row)
        status.textContent = visible.size ? '' : '일치하는 문서가 없습니다.'
    }

    function filter() {
        const current = ++request
        clearTimeout(debounce)
        const terms = normalize(query.value).split(/[\s/›]+/).filter(Boolean)
        if (!terms.length) return render(new Set(branch))
        status.textContent = '검색 중…'
        debounce = setTimeout(async () => {
            try {
                const notes = await getNotes()
                if (current !== request) return
                const matches = new Set(notes.filter(note => terms.every(term =>
                    note.heading.includes(term) || note.path.includes(term) || note.body.includes(term)
                )).map(note => note.url))
                render(new Set(branch.filter(row => matches.has(row.url))))
            } catch {
                if (current === request) status.textContent = '검색 문서를 불러오지 못했습니다. 다시 시도해 주세요.'
            }
        }, 160)
    }

    query.addEventListener('input', filter)
    form.addEventListener('submit', event => event.preventDefault())
    filters.addEventListener('change', ({target}) => {
        while (target.nextElementSibling) target.nextElementSibling.remove()
        selectBranch()
        filter()
    })
    form.addEventListener('reset', event => {
        event.preventDefault()
        query.value = ''
        filters.replaceChildren()
        selectBranch()
        filter()
        query.focus()
    })
    selectBranch()
    form.hidden = false
}

const categoryForm = document.querySelector('#category-filter')
if (categoryForm) setupCategory(categoryForm)
