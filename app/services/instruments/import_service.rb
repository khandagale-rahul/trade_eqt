class Instruments::ImportService
  def initialize(source)
    @source = source
  end

  def call
    @source.import
  end
end
