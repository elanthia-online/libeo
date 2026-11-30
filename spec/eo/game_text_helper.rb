# frozen_string_literal: true

# Real game lines, kept verbatim in spec/fixtures/game/<topic>.txt: the raw
# XML stream the game sent, one line per line, blank lines left out, and a
# leading "#" line naming the log each came from.
module GameText
  DIR = File.expand_path('../fixtures/game', __dir__)

  module_function

  # @param topic [String] the fixture's base name
  # @return [Array<String>] its lines, without the "#" header
  def lines(topic)
    File.readlines(File.join(DIR, "#{topic}.txt"), chomp: true).reject { |l| l.start_with?('#') }
  end

  # The one line that holds +text+.
  #
  # @return [String]
  def line(topic, text)
    found = lines(topic).select { |l| l.include?(text) }
    raise ArgumentError, "#{topic}: #{found.size} lines hold #{text.inspect}" unless found.size == 1

    found.first
  end

  # A line as a script that does not take XML sees it (dothistimeout,
  # reget): the stripping Lich's reget does, from lich-5 global_defs.rb.
  #
  # @return [String]
  def stripped(xml)
    xml.gsub(%r{<(compDef|inv|component|right|left|spell|prompt)[^>]*>.*?</\1>}m, '')
       .gsub(/<[^>]+>/, '').gsub('&gt;', '>').gsub('&lt;', '<')
  end
end
