# frozen_string_literal: true

module Picoride
  # ビルド専用Dockerイメージ(docker/esp32・docker/pico)の名前を決める。
  #
  # イメージのタグはgemのバージョンではなく、中に入っているツールチェインの
  # バージョンにしてある(`picoride-builder-esp32:idf-v5.5.4`、
  # `picoride-builder-pico:sdk-2.3.0`)。どのツールチェインが要るかを決めているのは
  # picoride ではなく、プロジェクトごとにcloneした R2P2-ESP32 / picoruby の側なので、
  # ビルドのたびにそのチェックアウトから要求バージョンを読み、合うタグを選ぶ:
  #
  #   esp32: <state_dir>/docker/Dockerfile の `ARG ESP_IDF_DOCKER_TAG=v5.5.4`
  #          (R2P2-ESP32 公式のDockerfile。無ければ `FROM espressif/idf:<tag>`)
  #   pico:  <state_dir>/mrbgems/picoruby-r2p2/r2p2_config.rb の `PICO_SDK_TAG = "2.3.0"`
  #          (picorubyの`r2p2:check_pico_sdk`がSDKのタグと一致することを要求する値)
  #
  # 読めなかったとき(ファイルが無い・書式が変わった)は DEFAULT_VERSIONS を使う。
  # 公開(rakelib/docker.rake)も同じ表記のタグでpushする。
  module BuilderImage
    FAMILIES = %w[esp32 pico].freeze

    # 要求バージョンが読めなかったときの既定値。docker/*/Dockerfile の ARG の既定値と揃える。
    DEFAULT_VERSIONS = {
      "esp32" => "v5.5.4",
      "pico" => "2.3.0"
    }.freeze

    # タグの接頭辞。バージョン番号だけだと何のバージョンか分からないので付ける。
    TAG_PREFIXES = {
      "esp32" => "idf-",
      "pico" => "sdk-"
    }.freeze

    # docker build に渡す --build-arg の名前(docker/*/Dockerfile)。
    BUILD_ARGS = {
      "esp32" => "ESP_IDF_VERSION",
      "pico" => "PICO_SDK_VERSION"
    }.freeze

    # 要求バージョンを書いているファイル(チェックアウトのルートからの相対パス)。
    REQUIREMENT_FILES = {
      "esp32" => "docker/Dockerfile",
      "pico" => "mrbgems/picoruby-r2p2/r2p2_config.rb"
    }.freeze

    # 自分でビルドしたイメージを使うための上書き用環境変数(先にあるものが優先)。
    OVERRIDE_ENVS = {
      "esp32" => %w[PICORIDE_ESP32_BUILDER_IMAGE PICORUBY_BUILDER_IMAGE],
      "pico" => %w[PICORIDE_PICO_BUILDER_IMAGE]
    }.freeze

    # バージョン文字列としてタグに使ってよい文字(Dockerのタグの制約 + 安全側)。
    VERSION_PATTERN = /\A[A-Za-z0-9][A-Za-z0-9._-]{0,100}\z/

    module_function

    def repository(family, prefix = BUILDER_IMAGE_PREFIX)
      "#{prefix}-#{family}"
    end

    def tag(family, version)
      "#{TAG_PREFIXES.fetch(family)}#{version}"
    end

    def name(family, version, prefix = BUILDER_IMAGE_PREFIX)
      "#{repository(family, prefix)}:#{tag(family, version)}"
    end

    # 要求ファイルの中身からバージョンを取り出す(見つからなければnil)。
    # rakelib/docker.rake が upstream から取ってきた中身にも使う。
    def parse_required_version(family, content)
      version =
        case family
        when "esp32"
          content[/^\s*ARG\s+ESP_IDF_DOCKER_TAG\s*=\s*"?([^\s"]+)"?/, 1] ||
            content[/^\s*FROM\s+espressif\/idf:([^\s$]+)/, 1]
        when "pico"
          content[/^\s*PICO_SDK_TAG\s*=\s*["']([^"']+)["']/, 1]
        end
      version if version&.match?(VERSION_PATTERN)
    end

    # チェックアウト(state_dir)が要求するツールチェインのバージョン。読めなければnil。
    def required_version(family, state_dir)
      path = File.join(state_dir, REQUIREMENT_FILES.fetch(family))
      return nil unless File.file?(path)

      parse_required_version(family, File.read(path))
    rescue SystemCallError
      nil
    end

    # ビルドに使うイメージ。{image:, version:, source:} を返す。
    #   source: :env(環境変数で上書き)/ :checkout(チェックアウトから読めた)/ :default
    def resolve(family, state_dir)
      override = OVERRIDE_ENVS.fetch(family).map { |key| ENV[key] }.find { |v| v && !v.empty? }
      return { image: override, version: nil, source: :env } if override

      version = required_version(family, state_dir)
      source = version ? :checkout : :default
      version ||= DEFAULT_VERSIONS.fetch(family)
      { image: name(family, version), version: version, source: source }
    end
  end
end
