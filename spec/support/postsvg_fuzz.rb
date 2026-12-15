# frozen_string_literal: true

# Generate reproducible drawings and arithmetic contract examples.
module ConverterFuzz
  def self.each_case
    seed = Integer(ENV.fetch("POSTSVG_SEED", "1408"))
    count = Integer(ENV.fetch("POSTSVG_ITERATIONS", "32"))
    raise ArgumentError, "expected 1..5000 iterations" unless (1..5000).cover?(count)

    random = Random.new(seed)
    count.times do |index|
      yield random, "seed=#{seed} iteration=#{index}"
    end
  end

  def self.each_program
    each_case do |random, label|
      x, y, dx, dy = Array.new(4) { random.rand(1..100) }
      copies = random.rand(1..5)
      paint = %w[stroke fill].sample(random: random)
      source = <<~PS
        #{random.rand(0..1)} setgray
        #{x} #{y} moveto
        #{copies} 1 add { #{dx} #{dy} rlineto } repeat
        #{paint}
      PS
      yield source, copies + 1, label
    end
  end

  def self.each_calculation
    operators = %w[add sub mul div idiv mod]
    each_case do |random, label|
      values = Array.new(random.rand(1..6)) do
        "#{random.rand(-100..100)} #{random.rand(0..4)} #{operators.sample(random: random)} pop"
      end
      yield values.join(" "), label
    end
  end
end
