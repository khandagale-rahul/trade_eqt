class Instruments::Exchange < ApplicationRecord
  enum :exchange, { nse: 1, bse: 2 }

  belongs_to :instrument
end
