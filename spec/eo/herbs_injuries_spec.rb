# frozen_string_literal: true

require_relative 'eo_helper'
require_relative '../../scripts/eo/herbs/table'
require_relative '../../scripts/eo/herbs/injuries'

# Which herb eherbs reaches for next. The character is a set of wound and
# scar ranks by body part; anything not named is 0.
RSpec.describe EO::Herbs::Injuries do
  # Lich's Wounds and Scars answer an area with the worst of its parts.
  areas = {
    head: %i[head], neck: %i[neck], nerves: %i[nsys], torso: %i[chest abdomen back leftEye rightEye],
    limbs: %i[leftArm leftHand rightArm rightHand leftLeg rightLeg]
  }
  short = { reye: :rightEye, leye: :leftEye, rarm: :rightArm, larm: :leftArm, rhand: :rightHand, lhand: :leftHand, rleg: :rightLeg, lleg: :leftLeg }
  body = lambda do |ranks|
    Module.new do
      areas.each { |area, parts| define_singleton_method(area) { parts.map { |part| ranks.fetch(part, 0) }.max } }
      areas.values.flatten.each { |part| define_singleton_method(part) { ranks.fetch(part, 0) } }
      short.each { |name, part| define_singleton_method(name) { ranks.fetch(part, 0) } }
      define_singleton_method(:nerves) { ranks.fetch(:nsys, 0) }
    end
  end

  def hurt(wounds: {}, scars: {}, health: 100, poison: false, disease: false)
    stub_const('Wounds', BODY.call(wounds))
    stub_const('Scars', BODY.call(scars))
    stub_const('Char', Struct.new(:health, :max_health, :percent_health).new(health, 100, health))
    described_class.define_singleton_method(:checkpoison) { poison }
    described_class.define_singleton_method(:checkdisease) { disease }
  end

  before { stub_const('BODY', body) }

  after do
    %i[checkpoison checkdisease].each { |m| described_class.singleton_class.remove_method(m) if described_class.singleton_class.method_defined?(m, false) }
  end

  def next_type(**options) = described_class.next_type(**options)

  describe '.next_type' do
    it 'is nothing for a whole character, and blood for one a little short of health' do
      hurt
      expect(next_type).to be_nil
      hurt(health: 93)
      expect(next_type).to be_nil
      hurt(health: 92)
      expect(next_type).to eq('blood')
    end

    it 'puts blood first under half health, then poison, then disease, before any wound' do
      hurt(health: 49, poison: true, disease: true, wounds: { head: 3 })
      expect(next_type).to eq('blood')
      expect(next_type(skip: ['blood'])).to eq('poison')
      expect(next_type(skip: %w[blood poison])).to eq('disease')
      expect(next_type(skip: %w[blood poison disease])).to eq('major head wound')
      hurt(health: 50, wounds: { head: 3 })
      expect(next_type).to eq('major head wound')
    end

    it 'takes major wounds before minor ones, wounds before scars, and head before neck, torso, limbs and nerves' do
      hurt(wounds: { nsys: 2, leftLeg: 1 }, scars: { head: 2 })
      expect(next_type).to eq('major nerve wound')
      hurt(wounds: { leftLeg: 1 }, scars: { head: 2 })
      expect(next_type).to eq('minor limb wound')
      hurt(wounds: { head: 2, neck: 3, chest: 2, rightArm: 2, nsys: 2 })
      expect(next_type).to eq('major head wound')
      expect(next_type(skip: ['head'])).to eq('major head wound') # the neck is a head herb too
      expect(next_type(skip: %w[head neck])).to eq('major organ wound')
      expect(next_type(skip: %w[head neck torso])).to eq('major limb wound')
      expect(next_type(skip: %w[head neck torso limbs])).to eq('major nerve wound')
      expect(next_type(skip: %w[head neck torso limbs nerves])).to be_nil
    end

    it 'names a severed limb and a missing eye before the scars, and each by its own skip' do
      hurt(scars: { head: 2, leftLeg: 3, rightEye: 3 })
      expect(next_type).to eq('severed limb')
      expect(next_type(skip: ['limbs'])).to eq('missing eye')
      expect(next_type(skip: %w[limbs torso])).to eq('major head scar')
      hurt(scars: { leftEye: 3 })
      expect(next_type).to eq('missing eye')
    end

    it 'takes major scars before minor, and leaves minor scars alone when told' do
      hurt(scars: { head: 1, chest: 2 })
      expect(next_type).to eq('major organ scar')
      hurt(scars: { head: 1 })
      expect(next_type).to eq('minor head scar')
      expect(next_type(skip_scars: true)).to be_nil
      hurt(scars: { head: 1, chest: 2 })
      expect(next_type(skip_scars: true)).to eq('major organ scar')
    end

    it 'falls back to blood after the wounds when a little short of health' do
      hurt(health: 80, wounds: { head: 1 })
      expect(next_type).to eq('minor head wound')
      expect(next_type(skip: ['head'])).to eq('blood')
      expect(next_type(skip: %w[head blood])).to be_nil
    end

    context 'when asked only for what stops a cast' do
      it 'looks at arms and hands, head, eyes and nerves, and not at legs, neck, chest or back' do
        hurt(wounds: { leftLeg: 3, neck: 3, chest: 3, back: 3 })
        expect(next_type(spellcast_only: true)).to be_nil
        hurt(wounds: { leftLeg: 3, rightHand: 1 })
        expect(next_type(spellcast_only: true)).to eq('minor limb wound')
        hurt(wounds: { rightEye: 2, nsys: 1, head: 1 })
        expect(next_type(spellcast_only: true)).to eq('minor head wound')
        expect(next_type(spellcast_only: true, skip: ['head'])).to eq('minor nerve wound')
        expect(next_type(spellcast_only: true, skip: %w[head nerves])).to eq('major organ wound')
      end

      it 'names a lost arm or eye, then major scars, and never a minor scar' do
        hurt(scars: { leftArm: 3, leftEye: 3, head: 2 })
        expect(next_type(spellcast_only: true)).to eq('severed limb')
        expect(next_type(spellcast_only: true, skip: ['limbs'])).to eq('missing eye')
        expect(next_type(spellcast_only: true, skip: %w[limbs torso])).to eq('major head scar')
        hurt(scars: { leftLeg: 3, head: 1, rightArm: 1 })
        expect(next_type(spellcast_only: true)).to be_nil
      end
    end

    context 'when asked only for what stops a bow' do
      it 'looks at arms and hands alone' do
        hurt(wounds: { head: 3, nsys: 3, rightEye: 3, leftLeg: 3 }, scars: { leftEye: 3 })
        expect(next_type(ranged_only: true)).to be_nil
        hurt(wounds: { head: 3, leftHand: 2 })
        expect(next_type(ranged_only: true)).to eq('major limb wound')
        hurt(scars: { rightArm: 2 })
        expect(next_type(ranged_only: true)).to eq('major limb scar')
        hurt(scars: { rightHand: 3 })
        expect(next_type(ranged_only: true)).to eq('severed limb')
      end

      it 'still puts blood, poison and disease first' do
        hurt(health: 40, poison: true, wounds: { leftHand: 2 })
        expect(next_type(ranged_only: true)).to eq('blood')
        expect(next_type(ranged_only: true, skip: ['blood'])).to eq('poison')
      end
    end
  end

  describe '.hurt?' do
    it 'is true for any wound, any scar, or health more than seven short' do
      hurt
      expect(described_class.hurt?).to be(false)
      hurt(health: 93)
      expect(described_class.hurt?).to be(false)
      hurt(health: 92)
      expect(described_class.hurt?).to be(true)
      hurt(wounds: { leftLeg: 1 })
      expect(described_class.hurt?).to be(true)
      hurt(scars: { nsys: 1 })
      expect(described_class.hurt?).to be(true)
    end
  end
end
