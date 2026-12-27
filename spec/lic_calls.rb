# frozen_string_literal: true

require 'prism'

# What a script asks of the library, read out of the .lic with Prism: every
# constant under EO it names, and every call it makes on one, with the
# arguments as written. A spec holds these against the library as loaded, so
# a constant that is gone, a keyword that was renamed or an argument too many
# fails there and not in the game.
module LicCalls
  # A call on a constant under EO.
  #
  # @!attribute const [String] the receiver, "EO::Guild::Taskmaster"
  # @!attribute name [Symbol] the method
  # @!attribute positional [Integer, nil] arguments by position, nil when a splat hides the count
  # @!attribute keywords [Array<Symbol>, nil] keywords written out, nil when a double splat hides them
  # @!attribute line [Integer]
  Call = Struct.new(:const, :name, :positional, :keywords, :line, keyword_init: true)

  # @param path [String] a script
  # @return [Array(Array<Array(String, Integer)>, Array<Call>)] the EO
  #   constants named, each with its line, and the calls on them
  def self.read(path)
    constants = []
    calls = []
    walk = lambda do |node|
      return unless node

      if eo?(node)
        constants << [node.slice, node.location.start_line]
      elsif node.is_a?(Prism::CallNode) && eo?(node.receiver)
        calls << call(node)
      end
      # the parts of a path are the path, not constants of their own
      node.compact_child_nodes.each { |child| walk.call(child) } unless eo?(node)
    end
    walk.call(Prism.parse(File.read(path)).value)
    [constants + calls.map { |c| [c.const, c.line] }, calls]
  end

  # @param node [Prism::Node, nil]
  # @return [Boolean] whether it is EO or a constant path that starts there
  def self.eo?(node)
    case node
    when Prism::ConstantReadNode then node.name == :EO
    when Prism::ConstantPathNode then node.parent ? eo?(node.parent) : false
    else false
    end
  end

  # @param node [Prism::CallNode]
  # @return [Call]
  def self.call(node)
    arguments = node.arguments&.arguments.to_a
    hash = arguments.last if arguments.last.is_a?(Prism::KeywordHashNode)
    plain = arguments - [hash]
    pairs = hash&.elements.to_a
    written = pairs.grep(Prism::AssocNode).map(&:key)
    hidden = pairs.any?(Prism::AssocSplatNode) || !written.all?(Prism::SymbolNode)
    Call.new(const: node.receiver.slice, name: node.name, line: node.location.start_line,
             positional: plain.any?(Prism::SplatNode) || plain.any?(Prism::ForwardingArgumentsNode) ? nil : plain.size,
             keywords: hidden ? nil : written.map { |key| key.unescaped.to_sym })
  end

  # Why a method would refuse a call as written, if it would.
  #
  # @param method [Method, UnboundMethod]
  # @param call [Call]
  # @return [String, nil]
  def self.refusal(method, call)
    kinds = method.parameters.group_by(&:first).transform_values { |list| list.map(&:last) }
    required = kinds.fetch(:req, []).size
    most = kinds.key?(:rest) ? nil : required + kinds.fetch(:opt, []).size
    takes_keywords = kinds.key?(:key) || kinds.key?(:keyreq) || kinds.key?(:keyrest)
    positional = call.positional
    # keywords handed to a method that takes none arrive as one hash
    positional += 1 if positional && !takes_keywords && call.keywords && !call.keywords.empty?
    if positional
      return "#{positional} for #{required}#{"..#{most}" unless most == required}" if positional < required
      return "#{positional} for #{required}#{"..#{most}" unless most == required}" if most && positional > most
    end
    return nil if call.keywords.nil? || !takes_keywords

    unknown = kinds.key?(:keyrest) ? [] : call.keywords - kinds.fetch(:key, []) - kinds.fetch(:keyreq, [])
    return "unknown keyword #{unknown.join(', ')}" unless unknown.empty?

    missing = kinds.fetch(:keyreq, []) - call.keywords
    missing.empty? ? nil : "missing keyword #{missing.join(', ')}"
  end
end
