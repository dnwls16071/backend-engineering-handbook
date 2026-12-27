"""Keep acronym titles consistent across generated topic pages and navigation."""

TOPIC_TITLES = {
    "ai/index.md": "AI",
    "api/index.md": "API",
    "인프라/aws/index.md": "AWS",
}


def on_page_markdown(markdown, *, page, **kwargs):
    title = TOPIC_TITLES.get(page.file.src_uri)
    if title and page.meta.get("handbook_count"):
        page.parent.title = title
        return markdown.replace(f"# {title.lower()}\n", f"# {title}\n", 1)
    return markdown
