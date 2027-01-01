// Reuse the theme's search panel. Fetch the index only on the first search.
const searchURL = new URL('search.json', document.currentScript.src)
const input = document.querySelector('#search')
const category = document.querySelector('#category-search')
const options = document.querySelector('#category-options')
const toggle = document.querySelector('.search__toggle')
const panel = document.querySelector('.search-content')
const filters = document.querySelector('#search-filters')
const summary = document.querySelector('#search-status')
const results = document.querySelector('#results')
const hint = summary.textContent
let index, timer
let revision = 0

const normalize = text => text.normalize('NFC').toLowerCase()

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

// Offer the next level from the entire selected branch, even for zero matches.
function filterByFolder(notes) {
    if (!category.value) return notes
    notes = notes.filter(note => note.folders[0] === category.value)
    let depth = 1
    for (const select of filters.children) {
        if (!select.value) return notes
        notes = notes.filter(note => note.folders[depth] === select.value)
        depth++
    }
    const names = [...new Set(notes.map(note => note.folders[depth]).filter(Boolean))]
    if (names.length) {
        const select = document.createElement('select')
        const label = depth === 1 ? '하위 주제' : '세부 주제'
        select.setAttribute('aria-label', label)
        select.add(new Option('전체 ' + label, ''))
        for (const name of names.sort((a, b) => a.localeCompare(b, 'ko', {numeric: true}))) {
            select.add(new Option(name, name))
        }
        filters.append(select)
    }
    return notes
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
    if (!terms.length && !category.value) {
        summary.textContent = hint
        return
    }
    summary.textContent = '검색 중…'
    timer = setTimeout(async () => {
        try {
            index ??= loadIndex()
            const notes = await index
            if (current === revision) showMatches(filterByFolder(notes), terms)
        } catch {
            index = undefined
            if (current === revision) summary.textContent = '문서를 불러오지 못했습니다. 다시 시도해 주세요.'
        }
    }, delay)
}

input.addEventListener('input', () => search(160))
input.form.addEventListener('submit', event => {
    event.preventDefault()
    search()
})
filters.addEventListener('change', ({target}) => {
    while (target.nextElementSibling) target.nextElementSibling.remove()
    search()
})

function updateCategory(option) {
    options.querySelector('[aria-current]')?.removeAttribute('aria-current')
    option?.setAttribute('aria-current', 'true')
    category.value = option?.value ?? ''
    filters.replaceChildren()
    document.querySelector('.search-tools').hidden = !category.value
    document.querySelector('#selected-category').textContent = category.value
    input.placeholder = category.value ? '선택한 카테고리에서 검색' : '문서 검색'
    search()
}

function setMenuOpen(open) {
    options.hidden = !open
    category.setAttribute('aria-expanded', String(open))
}

category.addEventListener('click', () => setMenuOpen(options.hidden))
options.addEventListener('click', event => {
    const option = event.target.closest('button')
    if (!option) return
    setMenuOpen(false)
    if (!panel.classList.contains('is--visible')) toggle.click()
    updateCategory(option)
    input.focus()
})

function dismissMenu(event) {
    if (!options.hidden && !category.parentElement.contains(event.target)) setMenuOpen(false)
}

document.addEventListener('click', dismissMenu)
document.addEventListener('focusin', dismissMenu)
// Handle Escape before the theme's keyup handler closes the search panel.
document.addEventListener('keyup', event => {
    if (event.key !== 'Escape' || options.hidden) return
    event.stopPropagation()
    setMenuOpen(false)
    category.focus()
}, true)
input.form.addEventListener('reset', event => {
    event.preventDefault()
    input.value = ''
    updateCategory()
    if (panel.classList.contains('is--visible')) input.focus()
})

// The theme closes the search panel on either the magnifier or Escape.
new MutationObserver(() => {
    if (!panel.classList.contains('is--visible')) input.form.reset()
}).observe(panel, {attributes: true, attributeFilter: ['class']})
