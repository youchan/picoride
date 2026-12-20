# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require "fileutils"
$LOAD_PATH.unshift File.expand_path("../../lib", __dir__)
require "picoride/version"
require "picoride/builder_image"

class BuilderImageTest < Minitest::Test
  B = Picoride::BuilderImage

  def setup
    @saved_env = B::OVERRIDE_ENVS.values.flatten.to_h { |k| [k, ENV.delete(k)] }
  end

  def teardown
    @saved_env.each { |k, v| v ? ENV[k] = v : ENV.delete(k) }
  end

  def test_parse_esp32_arg
    content = "ARG ESP_IDF_DOCKER_TAG=v5.5.4\nFROM espressif/idf:${ESP_IDF_DOCKER_TAG}\n"
    assert_equal "v5.5.4", B.parse_required_version("esp32", content)
  end

  def test_parse_esp32_from_fallback
    assert_equal "v5.4.1", B.parse_required_version("esp32", "FROM espressif/idf:v5.4.1\n")
  end

  def test_parse_esp32_from_with_variable_only
    assert_nil B.parse_required_version("esp32", "FROM espressif/idf:${TAG}\n")
  end

  def test_parse_pico
    assert_equal "2.3.0", B.parse_required_version("pico", %(PICO_SDK_TAG = "2.3.0"\n))
  end

  def test_parse_rejects_unsafe_version
    assert_nil B.parse_required_version("pico", %(PICO_SDK_TAG = "2.3.0; rm -rf /"\n))
  end

  def test_resolve_from_checkout
    Dir.mktmpdir do |dir|
      path = File.join(dir, B::REQUIREMENT_FILES["pico"])
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, %(PICO_SDK_TAG = "2.4.0"\n))
      assert_equal({ image: "youchan/picoride-builder-pico:sdk-2.4.0", version: "2.4.0", source: :checkout },
                   B.resolve("pico", dir))
    end
  end

  def test_resolve_default_when_missing
    Dir.mktmpdir do |dir|
      r = B.resolve("esp32", dir)
      assert_equal :default, r[:source]
      assert_equal "youchan/picoride-builder-esp32:idf-#{B::DEFAULT_VERSIONS['esp32']}", r[:image]
    end
  end

  def test_resolve_env_override
    ENV["PICORUBY_BUILDER_IMAGE"] = "legacy"
    assert_equal "legacy", B.resolve("esp32", "/nonexistent")[:image]
    ENV["PICORIDE_ESP32_BUILDER_IMAGE"] = "mine"
    assert_equal({ image: "mine", version: nil, source: :env }, B.resolve("esp32", "/nonexistent"))
  end
end
