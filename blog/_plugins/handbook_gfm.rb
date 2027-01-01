# frozen_string_literal: true

require "commonmarker"

# Jekyll caches the converted HTML. Keep site paths and metadata out of this step.
class Jekyll::Converters::Markdown::HandbookGFM
  OPTIONS = {
    extension: {
      alerts: true, autolink: true, footnotes: true, header_ids: "",
      strikethrough: true, table: true, tasklist: true
    },
    # The handbook contains authored HTML, including details/summary examples.
    render: { unsafe: true, tasklist_classes: true, gfm_quirks: true }
  }.freeze

  def initialize(_config); end

  def convert(content)
    Commonmarker.to_html(content, options: OPTIONS)
  end
end
