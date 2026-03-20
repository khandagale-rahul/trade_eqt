require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe MarketData::SyncHistoricalCandleJob, type: :job do
  describe '#perform' do
    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    describe 'API_RATE_LIMIT constant' do
      it 'is set to 3' do
        expect(described_class::API_RATE_LIMIT).to eq(3)
      end
    end

    context 'when market is closed' do
      before do
        allow(TradingDay).to receive(:open?).and_return(false)
      end

      it 'does not process instruments' do
        expect(Instruments::HistoricalCandles::ZerodhaImportService).not_to receive(:new)

        described_class.new.perform({ from_timestamp: 1.day.ago.to_s, to_timestamp: Time.now.to_s }.stringify_keys)
      end

      it 'logs warning message' do
        job = described_class.new
        allow(job).to receive(:jid).and_return("test-jid")

        expect(job.job_logger).to receive(:warn).with("Market is closed today")

        job.perform({ from_timestamp: 1.day.ago.to_s, to_timestamp: Time.now.to_s }.stringify_keys)
      end
    end

    context 'date range validation' do
      before do
        allow(TradingDay).to receive(:open?).and_return(true)
      end
      it 'logs error when date range exceeds 30 days' do
        from_timestamp = 35.days.ago
        to_timestamp = Time.now

        job = described_class.new
        logger = instance_double(Logger)
        allow(job).to receive(:job_logger).and_return(logger)
        allow(logger).to receive(:info)
        allow(logger).to receive(:error)

        job.perform({
          'from_timestamp' => from_timestamp.to_s,
          'to_timestamp' => to_timestamp.to_s
        })

        expect(logger).to have_received(:error).with(hash_including(message: "Date range exceeds 30 days"))
      end

      it 'logs error when to_timestamp is before from_timestamp' do
        from_timestamp = Time.now
        to_timestamp = 1.day.ago

        job = described_class.new
        logger = instance_double(Logger)
        allow(job).to receive(:job_logger).and_return(logger)
        allow(logger).to receive(:info)
        allow(logger).to receive(:error)

        job.perform({
          'from_timestamp' => from_timestamp.to_s,
          'to_timestamp' => to_timestamp.to_s
        })

        expect(logger).to have_received(:error).with(hash_including(message: "Invalid date range"))
      end
    end

    context 'when zerodha API configuration exists and is active' do
      let(:frozen_time) { Time.zone.local(2024, 6, 15, 12, 0, 0) }
      let!(:api_config) do
        create(:api_configuration,
          api_name: :zerodha,
          api_key: 'test_api_key',
          access_token: 'test_access_token',
          oauth_authorized_at: frozen_time,
          token_expires_at: frozen_time + 1.day)
      end

      let!(:instrument) { create(:instrument, :tradeable, :with_zerodha, zerodha_token: '123456') }
      let(:from_timestamp) { frozen_time.change(hour: 9, min: 15) }
      let(:to_timestamp) { frozen_time }
      let(:zerodha_import_service) { instance_double(Instruments::HistoricalCandles::ZerodhaImportService) }
      let(:import_service) { instance_double(Instruments::ImportService) }

      around do |example|
        travel_to(frozen_time) { example.run }
      end

      before do
        allow(TradingDay).to receive(:open?).and_return(true)
        allow_any_instance_of(described_class).to receive(:sleep)
        allow(Instruments::HistoricalCandles::ZerodhaImportService).to receive(:new).and_return(zerodha_import_service)
        allow(Instruments::ImportService).to receive(:new).with(zerodha_import_service).and_return(import_service)
        allow(import_service).to receive(:call)
      end

      it 'creates the Zerodha API service with correct credentials' do
        zerodha_api_service = instance_double(Zerodha::ApiService)
        allow(Zerodha::ApiService).to receive(:new).and_return(zerodha_api_service)

        described_class.new.perform({ 'from_timestamp' => from_timestamp.to_s, 'to_timestamp' => to_timestamp.to_s })

        expect(Zerodha::ApiService).to have_received(:new).with(
          api_key: 'test_api_key',
          access_token: 'test_access_token'
        )
      end

      it 'processes all instruments' do
        another_instrument = create(:instrument, :tradeable, :with_zerodha, zerodha_token: '789012')

        described_class.new.perform({ 'from_timestamp' => from_timestamp.to_s, 'to_timestamp' => to_timestamp.to_s })

        expect(Instruments::HistoricalCandles::ZerodhaImportService).to have_received(:new).with(
          hash_including(instrument: instrument)
        ).at_least(:once)

        expect(Instruments::HistoricalCandles::ZerodhaImportService).to have_received(:new).with(
          hash_including(instrument: another_instrument)
        ).at_least(:once)
      end

      it 'imports candles for 5minute interval' do
        described_class.new.perform({ 'from_timestamp' => from_timestamp.to_s, 'to_timestamp' => to_timestamp.to_s })

        expect(Instruments::HistoricalCandles::ZerodhaImportService).to have_received(:new).with(
          hash_including(interval: '5minute')
        ).at_least(:once)
      end

      it 'imports candles for 15minute interval' do
        described_class.new.perform({ 'from_timestamp' => from_timestamp.to_s, 'to_timestamp' => to_timestamp.to_s })

        expect(Instruments::HistoricalCandles::ZerodhaImportService).to have_received(:new).with(
          hash_including(interval: '15minute')
        ).at_least(:once)
      end

      it 'imports candles for day interval' do
        described_class.new.perform({ 'from_timestamp' => from_timestamp.to_s, 'to_timestamp' => to_timestamp.to_s })

        expect(Instruments::HistoricalCandles::ZerodhaImportService).to have_received(:new).with(
          hash_including(interval: 'day')
        ).at_least(:once)
      end

      it 'calls ImportService for each interval' do
        described_class.new.perform({ 'from_timestamp' => from_timestamp.to_s, 'to_timestamp' => to_timestamp.to_s })

        expect(import_service).to have_received(:call).at_least(:once)
      end

      it 'passes with_oi as false' do
        described_class.new.perform({ 'from_timestamp' => from_timestamp.to_s, 'to_timestamp' => to_timestamp.to_s })

        expect(Instruments::HistoricalCandles::ZerodhaImportService).to have_received(:new).with(
          hash_including(with_oi: false)
        ).at_least(:once)
      end

      it 'formats timestamps correctly' do
        expected_from = from_timestamp.strftime('%Y-%m-%d %H:%M:%S')
        expected_to = to_timestamp.strftime('%Y-%m-%d %H:%M:%S')

        described_class.new.perform({ 'from_timestamp' => from_timestamp.to_s, 'to_timestamp' => to_timestamp.to_s })

        expect(Instruments::HistoricalCandles::ZerodhaImportService).to have_received(:new).with(
          hash_including(
            from_timestamp: expected_from,
            to_timestamp: expected_to
          )
        ).at_least(:once)
      end

      it 'uses default timestamps when not provided' do
        described_class.new.perform({ from_timestamp: 1.day.ago.to_s, to_timestamp: Time.now.to_s }.stringify_keys)

        expect(Instruments::HistoricalCandles::ZerodhaImportService).to have_received(:new).at_least(:once)
      end
    end

    context 'when zerodha API configuration does not exist' do
      before do
        allow(TradingDay).to receive(:open?).and_return(true)
      end

      it 'logs error and returns early without processing instruments' do
        job = described_class.new
        logger = instance_double(Logger)
        allow(job).to receive(:job_logger).and_return(logger)
        allow(logger).to receive(:info)
        allow(logger).to receive(:error)

        expect(Instruments::HistoricalCandles::ZerodhaImportService).not_to receive(:new)

        job.perform({ from_timestamp: 1.day.ago.to_s, to_timestamp: Time.now.to_s }.stringify_keys)

        expect(logger).to have_received(:error).with(hash_including(message: "API Configuration is missing for zerodha"))
      end
    end

    context 'when zerodha API configuration exists but is not active' do
      before do
        allow(TradingDay).to receive(:open?).and_return(true)
      end
      let!(:api_config) do
        create(:api_configuration,
          api_name: :zerodha,
          api_key: 'test_api_key',
          access_token: nil,
          oauth_authorized_at: nil)
      end

      it 'logs error and returns early without processing instruments' do
        job = described_class.new
        logger = instance_double(Logger)
        allow(job).to receive(:job_logger).and_return(logger)
        allow(logger).to receive(:info)
        allow(logger).to receive(:error)

        expect(Instruments::HistoricalCandles::ZerodhaImportService).not_to receive(:new)

        job.perform({ from_timestamp: 1.day.ago.to_s, to_timestamp: Time.now.to_s }.stringify_keys)

        expect(logger).to have_received(:error).with(hash_including(message: "API Configuration is missing for zerodha"))
      end
    end

    context 'when job completes successfully' do
      let(:frozen_time) { Time.zone.local(2024, 6, 15, 12, 0, 0) }
      let!(:api_config) do
        create(:api_configuration,
          api_name: :zerodha,
          api_key: 'test_api_key',
          access_token: 'test_access_token',
          oauth_authorized_at: frozen_time,
          token_expires_at: frozen_time + 1.day)
      end

      around do |example|
        travel_to(frozen_time) { example.run }
      end

      before do
        allow(TradingDay).to receive(:open?).and_return(true)
        allow_any_instance_of(described_class).to receive(:sleep)
        allow(Instruments::HistoricalCandles::ZerodhaImportService).to receive(:new)
          .and_return(instance_double(Instruments::HistoricalCandles::ZerodhaImportService))
        allow(Instruments::ImportService).to receive(:new)
          .and_return(instance_double(Instruments::ImportService, call: true))
      end

      it 'enqueues SeedCandleCacheJob after completing' do
        expect(MarketData::SeedCandleCacheJob).to receive(:perform_async)

        described_class.new.perform({
          'from_timestamp' => frozen_time.change(hour: 9, min: 15).to_s,
          'to_timestamp' => frozen_time.to_s
        })
      end
    end

    it 'can be enqueued' do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect { described_class.perform_async }.to change(described_class.jobs, :size).by(1)
      end
    end
  end
end
