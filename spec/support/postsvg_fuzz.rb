# frozen_string_literal: true

# Generate small, reproducible drawing programs with runtime loop counts.
module ConverterFuzz
  def self.each_program
    seed = Integer(ENV.fetch("POSTSVG_SEED", "1408"))
    count = Integer(ENV.fetch("POSTSVG_ITERATIONS", "32"))
    raise ArgumentError, "expected 1..5000 iterations" unless (1..5000).cover?(count)

    random = Random.new(seed)
    count.times do |index|
      x, y, dx, dy = Array.new(4) { random.rand(1..100) }
      copies = random.rand(1..5)
      paint = %w[stroke fill].sample(random: random)
      source = <<~PS
        #{random.rand(0..1)} setgray
        #{x} #{y} moveto
        #{copies} 1 add { #{dx} #{dy} rlineto } repeat
        #{paint}
      PS
      yield source, copies + 1, "seed=#{seed} iteration=#{index}"
    end
  end
end
