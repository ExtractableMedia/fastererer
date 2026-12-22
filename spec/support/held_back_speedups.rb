# frozen_string_literal: true

shared_context 'with no shipped speedup held back' do
  before do
    shipped = Fastererer::DefaultConfig.load
    defaults = shipped.merge('speedups' => shipped['speedups'].transform_values { true })
    allow(Fastererer::DefaultConfig).to receive(:load).and_return(defaults)
  end
end

shared_context 'with a shipped speedup held back' do
  before do
    shipped = Fastererer::DefaultConfig.load
    speedups = shipped['speedups'].transform_values { true }.merge('gsub_vs_tr' => 'pending')
    allow(Fastererer::DefaultConfig).to receive(:load).and_return(
      shipped.merge('speedups' => speedups)
    )
  end
end
