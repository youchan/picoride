# frozen_string_literal: true

module Picoride
  VERSION = "0.1.2"

  # ビルド専用Dockerイメージ(docker/esp32・docker/pico)のDocker Hub上の名前の接頭辞。
  # 実際のイメージ名は "#{BUILDER_IMAGE_PREFIX}-<esp32|pico>:<idf-|sdk-><ツールチェインのバージョン>"
  # (builder_image.rb)。タグはgemのバージョンとは独立していて、どのツールチェインを
  # 使うかはプロジェクトのチェックアウト(R2P2-ESP32 / picoruby)が要求するバージョンで決まる。
  #
  # サーバー(builder_image.rb)と、gemには含めない公開用のRakeタスク(rakelib/docker.rake。
  # GitHub Actionsもこれを使う)の両方がここを参照する。
  BUILDER_IMAGE_PREFIX = "youchan/picoride-builder"
end
