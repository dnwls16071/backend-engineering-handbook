# frozen_string_literal: true

require "cgi"
require "json"
require "nokogiri"
require "open3"
require "rouge"

# Treat the existing notes as posts in memory. No front matter or _posts copies.
module Handbook
  ROOT = File.expand_path("../..", __dir__)

  def self.commit_dates
    return {} unless File.exist?(File.join(ROOT, ".git"))

    log, status = Open3.capture2("git", "-c", "core.quotePath=false", "log",
                                "--format=@%ct", "--name-only", "--", "*.md", chdir: ROOT)
    raise "Cannot read document history" unless status.success?

    dates = {}
    time = nil
    log.each_line(chomp: true) do |line|
      if line.start_with?("@")
        time = Time.at(line[1..].to_i)
      elsif !line.empty?
        dates[line.unicode_normalize] ||= time
      end
    end
    dates
  end

  # Read the image next to its note, but publish it at its original URL.
  class Image < Jekyll::StaticFile
    attr_reader :path

    def initialize(site, path, published_path)
      super(site, ROOT, File.dirname(published_path), File.basename(published_path))
      @path = path
    end
  end

  class Notes
    # GitHub's 16px Octicons, inlined so the icon inherits the title color.
    ALERT_ICONS = {
      "NOTE" => "info", "TIP" => "light-bulb", "IMPORTANT" => "report",
      "WARNING" => "alert", "CAUTION" => "stop"
    }.transform_values do |name|
      File.read(File.join(__dir__, "../assets/octicons", "#{name}.svg")).strip
    end.freeze

    def initialize(site)
      @site = site
      @routes = {}
      @images = {}
      @folders = site.config.fetch("handbook_folders").to_h { |name, old| [name, old || name] }
      @post_prefixes = site.config.fetch("handbook_post_prefixes", {})
    end

    def load
      dates = Handbook.commit_dates
      categories = []
      archives = Hash.new { |h, k| h[k] = [] }
      @folders.each do |folder, original|
        entries = []
        group, *topics = original.split("/")
        prefix = @post_prefixes.fetch(group, group)
        Dir.glob("#{folder}/**/*.md", base: ROOT).sort.each do |file|
          next if File.basename(file) == "AGENTS.md"

          file = file.unicode_normalize
          path = File.join(ROOT, file)
          next if File.symlink?(path)
          body = File.read(path, encoding: "UTF-8").strip
          next if body.empty?

          title = body[/\A# +(.+)$/, 1] || File.basename(file, ".md")
          body = "# #{title}\n\n#{body}" unless body.start_with?("# ")
          relative = file.delete_prefix(folder + "/")
          published = File.join(prefix, *topics, relative)
          # A note saved during the build must not be skipped as a future post.
          date = dates[file] || dates[File.join(original, relative)] || dates[published] ||
                 [File.mtime(path), @site.time].min
          folders = relative.split("/")[0...-1]
          tags = topics + folders
          slug = published.delete_suffix(".md").split("/").map { |part| Jekyll::Utils.slugify(part) }.join("/")
          post = Jekyll::Document.new(path, site: @site, collection: @site.posts)
          post.content = body
          post.data.merge!(@site.frontmatter_defaults.all("", :posts))
          post.data.merge!(
            "draft" => false,
            "title" => title, "date" => date, "last_modified_at" => date,
            # Suppress the categories Jekyll infers from the source path.
            "categories" => [], "tags" => tags,
            "permalink" => "/#{slug}/", "handbook_source" => file
          )
          @site.posts.docs << post
          @routes[file] = post.url
          entry = { "title" => title, "url" => post.url, "folders" => folders }
          entries << entry
          archives[group] << entry.merge("folders" => tags) if group != folder
        end
        next if entries.empty?

        page = category_page(folder, entries)
        categories << { "name" => folder, "url" => page.url, "group" => group }
      end
      # Old category bookmarks still list the same documents, outside the flat grid.
      archives.each do |group, entries|
        category_page(group, entries)
        category_page(@post_prefixes[group], entries) if @post_prefixes.key?(group)
      end
      @site.data["handbook_categories"] = categories
      @site.posts.docs.sort!
      Jekyll.logger.info "Handbook:", "#{@routes.size} posts"
    end

    def category_page(name, entries)
      directory = "categories/#{Jekyll::Utils.slugify(name)}"
      page = Jekyll::PageWithoutAFile.new(@site, @site.source, directory, "index.html")
      page.data.merge!("title" => name, "layout" => "category-list",
                       "author_profile" => true, "documents" => entries)
      @site.pages << page
      page
    end

    # Only referenced images inside the published folders enter the build.
    def image(file)
      return @images[file] if @images.key?(file)
      path = File.join(ROOT, file)
      unless @folders.include?(file.split("/").first) && file.match?(/\.(png|jpe?g|gif|webp|svg|avif)\z/i) &&
             File.file?(path) && File.realpath(path).unicode_normalize == path
        raise "Missing or invalid image: #{file}"
      end
      folder, rest = file.split("/", 2)
      original = File.join(@folders.fetch(folder), rest)
      asset = Image.new(@site, path, original)
      @site.static_files << asset
      # Some images were shared before the ai/ and api/ directories were renamed.
      group, tail = original.split("/", 2)
      if (prefix = @post_prefixes[group])
        @site.static_files << Image.new(@site, path, File.join(prefix, tail))
      end
      @images[file] = "/" + asset.url
    end

    def format_markdown(html)
      # The theme adds its own permalink to each heading with an ID.
      html.css("a.anchor[data-heading-content]").remove
      html.css(".markdown-alert-title").each do |title|
        type = title.text.strip.upcase
        next unless ALERT_ICONS.key?(type)

        id = "alert-#{type.downcase}"
        title.parent["id"] ||= id unless html.at_css("##{id}")
        title.prepend_child(ALERT_ICONS.fetch(type))
      end

      html.css("pre > code").each do |code|
        pre = code.parent
        pre.add_class("highlight")
        pre.wrap("<div class=\"highlight\"></div>")
        language = code["class"].to_s[/\blanguage-(\S+)/, 1]
        lexer = Rouge::Lexer.find(language) if language
        next unless lexer

        code.inner_html = Rouge::Formatters::HTML.new.format(lexer.lex(code.text))
      end
    end

    def convert(post)
      file = post.data.fetch("handbook_source")
      html = Nokogiri::HTML5.fragment(post.content)
      format_markdown(html)
      html.css("a[href], img[src]").each do |node|
        attr = node.name == "img" ? "src" : "href"
        url = node[attr]
        next if url.match?(%r{\A(?:[a-z]+:|/|#)}i)

        name, suffix = url.split(/(?=[?#])/, 2)
        target = File.expand_path(CGI.unescapeURIComponent(name), File.dirname(post.path))
        relative = target.delete_prefix(ROOT + "/").unicode_normalize
        link = @routes[relative] || image(relative)
        node[attr] = @site.baseurl.to_s + link + suffix.to_s
        node["loading"] = "lazy" if node.name == "img"
      end
      html.css("img[src]").each do |image|
        next if image.ancestors("a").any? || !image["src"].start_with?("/")

        image.wrap("<a></a>")
        image.parent["href"] = image["src"]
      end
      post.data["has_mermaid"] = !!html.at_css("code.language-mermaid")
      post.data["search_text"] = html.text.gsub(/\s+/, " ").strip
      summary = html.element_children.select { |node| node.name == "p" }
                    .map { |node| node.text.strip }.find { |text| !text.empty? }
      summary ||= html.at_css("li, p:not(.markdown-alert-title), h2")&.text
      text = summary.to_s.gsub(/\s+/, " ").strip
      if text.length > 100
        sentence = text[0, 100][/\A.*[.!?](?=\s)/]
        text = sentence || text[0, 100].sub(/\s+\S*\z/, "") + "…"
      end
      post.data["excerpt"] = text
      post.content = html.to_html
    end
  end
end

Jekyll::Hooks.register :site, :post_read do |site|
  notes = Handbook::Notes.new(site)
  site.config["handbook_notes"] = notes
  notes.load
end

Jekyll::Hooks.register :posts, :post_convert do |post|
  post.site.config.fetch("handbook_notes").convert(post) if post.data["handbook_source"]
end

# A malformed Liquid template can build successfully but break both searches.
Jekyll::Hooks.register :site, :post_render do |site|
  index = site.pages.find { |page| page.url == "/assets/search.json" }
  raise "Missing search index" unless index

  notes = JSON.parse(index.output)
  urls = site.posts.docs.map { |post| CGI.unescapeURIComponent(site.baseurl.to_s + post.url) }
  indexed = notes.map { |note| CGI.unescapeURIComponent(note.fetch("url")) }
  unless indexed.sort == urls.sort && indexed.uniq.size == notes.size
    raise "Search URL mismatch: #{(urls - indexed).first.inspect} / #{(indexed - urls).first.inspect}"
  end
  notes.each do |note|
    next if note["folders"].is_a?(Array) && %w[title text].all? { |key| note[key].is_a?(String) }

    raise "Invalid search fields for #{note['url']}"
  end
end
