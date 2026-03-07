class MarketIndices::Instrument < ApplicationRecord
  belongs_to :market_index
  belongs_to :instrument
end
