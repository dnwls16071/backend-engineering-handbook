# frozen_string_literal: true

require "cgi"
require "nokogiri"
require "open3"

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

  class Notes
    def initialize(site)
      @site = site
      @routes = {}
      @images = {}
      @folders = site.config.fetch("handbook_folders")
    end

    def load
      dates = Handbook.commit_dates
      @folders.each do |folder|
        Dir.glob("#{folder}/**/*.md", base: ROOT).sort.each do |file|
          next if File.basename(file) == "AGENTS.md"

          file = file.unicode_normalize
          path = File.join(ROOT, file)
          next if File.symlink?(path)
          body = File.read(path, encoding: "UTF-8").strip
          next if body.empty?

          title = body[/\A# +(.+)$/, 1] || File.basename(file, ".md")
          body = body.sub(/\A# +.+$/, "").strip
          # A note saved during the build must not be skipped as a future post.
          date = dates.fetch(file) { [File.mtime(path), @site.time].min }
          parts = file.delete_suffix(".md").split("/")
          slug = parts.map { |part| Jekyll::Utils.slugify(part) }.join("/")
          post = Jekyll::Document.new(path, site: @site, collection: @site.posts)
          post.content = body
          post.data.merge!(@site.frontmatter_defaults.all("", :posts))
          post.data.merge!(
            "draft" => false,
            "title" => title, "date" => date, "last_modified_at" => date,
            # Suppress the categories Jekyll infers from the source path.
            "categories" => [], "tags" => parts[1...-1],
            "permalink" => "/#{slug}/", "handbook_source" => file
          )
          @site.posts.docs << post
          @routes[file] = post.url
        end
      end
      @site.posts.docs.sort!
      Jekyll.logger.info "Handbook:", "#{@routes.size} posts"
    end

    # Only referenced images inside the published folders enter the build.
    def image(file)
      return @images[file] if @images.key?(file)
      path = File.join(ROOT, file)
      unless @folders.include?(file.split("/").first) && file.match?(/\.(png|jpe?g|gif|webp|svg|avif)\z/i) &&
             File.file?(path) && File.realpath(path).unicode_normalize == path
        raise "Missing or invalid image: #{file}"
      end
      asset = Jekyll::StaticFile.new(@site, ROOT, File.dirname(file), File.basename(file))
      @site.static_files << asset
      @images[file] = "/" + asset.url
    end

    def convert(post)
      file = post.data.fetch("handbook_source")
      html = Nokogiri::HTML5.fragment(post.content)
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
      summary = html.element_children.select { |node| node.name == "p" }
                    .map { |node| node.text.strip }.find { |text| !text.empty? }
      summary ||= html.at_css("li, p, h2")&.text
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
