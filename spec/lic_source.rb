# frozen_string_literal: true

require 'prism'

# The scripts cannot be loaded outside Lich, so a spec reads the methods it
# tests out of the .lic with Prism and evaluates them in a module of
# stand-ins.
module LicSource
  # @param script [String] the file name under scripts/, as 'eherbs.lic'
  # @param names [Array<Symbol>] the methods to read
  # @param within [String, nil] only methods inside the module or class of this name
  # @return [Hash{Symbol => String}] each method's source, by name
  def self.methods(script, *names, within: nil)
    path = File.expand_path("../scripts/#{script}", __dir__)
    found = {}
    walk = lambda do |node, inside|
      return unless node

      inside = true if node.is_a?(Prism::ModuleNode) && node.constant_path.slice == within
      found[node.name] ||= node.slice if inside && node.is_a?(Prism::DefNode) && names.include?(node.name)
      node.compact_child_nodes.each { |child| walk.call(child, inside) }
    end
    walk.call(Prism.parse(File.read(path)).value, within.nil?)
    missing = names - found.keys
    raise ArgumentError, "#{script}: no method #{missing.join(', ')}" unless missing.empty?

    found
  end

  # A module with the methods evaluated in it.
  #
  # @return [Module]
  def self.module_with(script, *names, within: nil)
    mod = Module.new
    methods(script, *names, within: within).each_value { |source| mod.module_eval(source) }
    mod
  end
end
