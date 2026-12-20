# frozen_string_literal: true

# ビルド専用Dockerイメージ(docker/esp32・docker/pico)のビルドとDocker Hubへの公開。
# gemを使う人には不要なメンテナー向けのタスクなので、gemには含めない
# (picoride.gemspec で rakelib/ を除外している。Rakeは rakelib/*.rake を自動で読み込む)。
#
# イメージのタグはツールチェインのバージョン(lib/picoride/builder_image.rb):
#   youchan/picoride-builder-esp32:idf-v5.5.4
#   youchan/picoride-builder-pico:sdk-2.3.0
# サーバーはプロジェクトのチェックアウトが要求するバージョンのタグをpullするので、
# upstream(R2P2-ESP32 / picoruby)が要求バージョンを上げたら、そのバージョンの
# イメージを公開すればよい(gemのリリースは要らない)。
#
#   rake docker:required                # upstream が今要求しているバージョンと公開状況
#   rake docker:images                  # 既定バージョンのイメージ名
#   rake "docker:build[pico,2.4.0]"     # ローカルにビルド(今のマシンのアーキテクチャのみ)
#   rake docker:build                   # 両方を既定バージョンで
#   rake "docker:push[esp32,v5.5.4]"    # linux/amd64・linux/arm64 でビルドしてpush
#   rake "docker:tags[pico,2.4.0]"      # pushするタグを出力(GitHub Actions用)
#   rake docker:missing                 # upstream の要求に対して未公開のものをJSONで出力(Actions用)
#
# バージョンを省略すると builder_image.rb の DEFAULT_VERSIONS を使う。
# docker:push の前に `docker login` しておくこと。対象アーキテクチャは PLATFORMS
# 環境変数で変えられる(例: PLATFORMS=linux/amd64 rake docker:push)。別アーキテクチャの
# ビルドにはQEMUが要る(Docker Desktopなら設定不要。Linuxでは
# `docker run --privileged --rm tonistiigi/binfmt --install all` を一度実行する)。
# フォークで自分の名前空間に公開したい場合は IMAGE_PREFIX で接頭辞を差し替える
# (例: IMAGE_PREFIX=someone/picoride-builder。サーバー側は
# PICORIDE_{ESP32,PICO}_BUILDER_IMAGE で使うイメージを指定する)。
# 通常は .github/workflows/docker.yml が毎日 docker:missing を見て、足りないものを公開する。
require "json"
require "net/http"
require "open3"
require "uri"
require_relative "../lib/picoride/version"
require_relative "../lib/picoride/builder_image"

namespace :docker do
  builder = Picoride::BuilderImage
  families = builder::FAMILIES
  prefix = -> { ENV.fetch("IMAGE_PREFIX", Picoride::BUILDER_IMAGE_PREFIX) }
  image_name = ->(family, version) { builder.name(family, version, prefix.call) }
  dockerfile_dir = ->(family) { File.expand_path("../docker/#{family}", __dir__) }

  # サーバーがcloneするのと同じ、各upstreamのデフォルトブランチ上の要求ファイル。
  upstream_urls = {
    "esp32" => "https://raw.githubusercontent.com/picoruby/R2P2-ESP32/HEAD/#{builder::REQUIREMENT_FILES['esp32']}",
    "pico" => "https://raw.githubusercontent.com/picoruby/picoruby/HEAD/#{builder::REQUIREMENT_FILES['pico']}"
  }

  upstream_version = lambda do |family|
    url = URI(upstream_urls.fetch(family))
    res = Net::HTTP.get_response(url)
    abort "failed to fetch #{url}: #{res.code}" unless res.is_a?(Net::HTTPSuccess)
    builder.parse_required_version(family, res.body) or abort "required version not found in #{url}"
  end

  published = lambda do |name|
    _out, status = Open3.capture2e("docker", "buildx", "imagetools", "inspect", name)
    status.success?
  end

  select_families = lambda do |args|
    family = args[:family]
    next families unless family
    abort "unknown family: #{family} (esp32 or pico)" unless families.include?(family)
    [family]
  end

  version_for = lambda do |family, args|
    version = args[:version] || builder::DEFAULT_VERSIONS.fetch(family)
    abort "invalid version: #{version}" unless version.match?(builder::VERSION_PATTERN)
    version
  end

  build_args = ->(family, version) { ["--build-arg", "#{builder::BUILD_ARGS.fetch(family)}=#{version}"] }

  desc "Print the builder image names for the default toolchain versions"
  task :images, [:family] do |_t, args|
    select_families.call(args).each do |family|
      puts "#{family}: #{image_name.call(family, builder::DEFAULT_VERSIONS.fetch(family))}"
    end
  end

  desc "Show the toolchain versions upstream (R2P2-ESP32 / picoruby) requires now, and whether they're published"
  task :required do
    families.each do |family|
      version = upstream_version.call(family)
      name = image_name.call(family, version)
      notes = []
      notes << (published.call(name) ? "published" : "NOT published")
      default = builder::DEFAULT_VERSIONS.fetch(family)
      notes << "DEFAULT_VERSIONS is #{default}" if default != version
      puts "#{family}: #{version} -> #{name} (#{notes.join(', ')})"
    end
  end

  desc "Print a JSON list of {family, version} that upstream requires but aren't published (GitHub Actions)"
  task :missing do
    missing = families.filter_map do |family|
      version = upstream_version.call(family)
      { family: family, version: version } unless published.call(image_name.call(family, version))
    end
    puts JSON.generate(missing)
  end

  desc "Print the tag docker:push publishes (used by GitHub Actions)"
  task :tags, [:family, :version] do |_t, args|
    select_families.call(args).each { |family| puts image_name.call(family, version_for.call(family, args)) }
  end

  desc "Build builder image(s) locally (family: esp32 or pico, default both; version: toolchain version)"
  task :build, [:family, :version] do |_t, args|
    select_families.call(args).each do |family|
      version = version_for.call(family, args)
      sh "docker", "build", *build_args.call(family, version), "-t", image_name.call(family, version),
         dockerfile_dir.call(family)
    end
  end

  desc "Build multi-arch builder image(s) and push to Docker Hub (family: esp32 or pico, default both; version)"
  task :push, [:family, :version] do |_t, args|
    platforms = ENV.fetch("PLATFORMS", "linux/amd64,linux/arm64")
    select_families.call(args).each do |family|
      version = version_for.call(family, args)
      sh "docker", "buildx", "build", "--platform", platforms, "--push", *build_args.call(family, version),
         "-t", image_name.call(family, version), dockerfile_dir.call(family)
    end
  end
end
