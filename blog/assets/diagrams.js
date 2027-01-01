// Keep the original code readable if the renderer is unavailable.
if (window.mermaid) {
    mermaid.initialize({startOnLoad: false, securityLevel: 'strict', theme: 'dark'})
    document.querySelectorAll('.markdown-body code.language-mermaid').forEach(async (code, i) => {
        const container = document.createElement('div')
        container.className = 'mermaid-diagram'
        try {
            const {svg} = await mermaid.render(`diagram-${i}`, code.textContent)
            container.innerHTML = svg
            code.closest('div.highlight').replaceWith(container)
        } catch (error) {
            console.warn('Mermaid diagram could not be rendered', error)
        }
    })
}
