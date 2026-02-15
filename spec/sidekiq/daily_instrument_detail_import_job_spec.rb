require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe MarketData::DailyInstrumentDetailImportJob, type: :job do
  describe '#perform' do
    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    context 'when market is closed' do
      before do
        allow(TradingDay).to receive(:open?).and_return(false)
      end

      it 'does not process imports' do
        expect(Instruments::Imports::Exchange::NseService).not_to receive(:new)
        expect(Instruments::Imports::Exchange::BseService).not_to receive(:new)

        described_class.new.perform
      end

      it 'logs warning message' do
        job = described_class.new
        allow(job).to receive(:jid).and_return("test-jid")

        expect(job.job_logger).to receive(:warn).with("Market is closed today")

        job.perform
      end
    end

    context 'when market is open' do
      before do
        allow(TradingDay).to receive(:open?).and_return(true)
      end

      it 'calls NSE import service' do
      nse_service = instance_double(Instruments::Imports::Exchange::NseService)
      nse_import_service = instance_double(Instruments::ImportService)

      allow(Instruments::Imports::Exchange::NseService).to receive(:new).and_return(nse_service)
      allow(Instruments::ImportService).to receive(:new).with(nse_service).and_return(nse_import_service)
      allow(nse_import_service).to receive(:call)

      bse_service = instance_double(Instruments::Imports::Exchange::BseService)
      bse_import_service = instance_double(Instruments::ImportService)
      allow(Instruments::Imports::Exchange::BseService).to receive(:new).and_return(bse_service)
      allow(Instruments::ImportService).to receive(:new).with(bse_service).and_return(bse_import_service)
      allow(bse_import_service).to receive(:call)

      upstox_service = instance_double(Instruments::Imports::DataProvider::UpstoxMisService)
      upstox_import_service = instance_double(Instruments::ImportService)
      allow(Instruments::Imports::DataProvider::UpstoxMisService).to receive(:new).and_return(upstox_service)
      allow(Instruments::ImportService).to receive(:new).with(upstox_service).and_return(upstox_import_service)
      allow(upstox_import_service).to receive(:call)

      described_class.new.perform

      expect(Instruments::Imports::Exchange::NseService).to have_received(:new)
      expect(nse_import_service).to have_received(:call)
    end

      it 'calls BSE import service' do
        nse_service = instance_double(Instruments::Imports::Exchange::NseService)
        nse_import_service = instance_double(Instruments::ImportService)
        allow(Instruments::Imports::Exchange::NseService).to receive(:new).and_return(nse_service)
        allow(Instruments::ImportService).to receive(:new).with(nse_service).and_return(nse_import_service)
        allow(nse_import_service).to receive(:call)

        bse_service = instance_double(Instruments::Imports::Exchange::BseService)
        bse_import_service = instance_double(Instruments::ImportService)
        allow(Instruments::Imports::Exchange::BseService).to receive(:new).and_return(bse_service)
        allow(Instruments::ImportService).to receive(:new).with(bse_service).and_return(bse_import_service)
        allow(bse_import_service).to receive(:call)

        upstox_service = instance_double(Instruments::Imports::DataProvider::UpstoxMisService)
        upstox_import_service = instance_double(Instruments::ImportService)
        allow(Instruments::Imports::DataProvider::UpstoxMisService).to receive(:new).and_return(upstox_service)
        allow(Instruments::ImportService).to receive(:new).with(upstox_service).and_return(upstox_import_service)
        allow(upstox_import_service).to receive(:call)

        described_class.new.perform

        expect(Instruments::Imports::Exchange::BseService).to have_received(:new)
        expect(bse_import_service).to have_received(:call)
      end
    end

    context 'when zerodha API configuration exists and is active' do
      before do
        allow(TradingDay).to receive(:open?).and_return(true)
      end
      let!(:api_config) do
        create(:api_configuration,
          api_name: :zerodha,
          api_key: 'test_api_key',
          access_token: 'test_access_token',
          oauth_authorized_at: Time.current,
          token_expires_at: 1.day.from_now)
      end

      before do
        nse_service = instance_double(Instruments::Imports::Exchange::NseService)
        nse_import_service = instance_double(Instruments::ImportService)
        allow(Instruments::Imports::Exchange::NseService).to receive(:new).and_return(nse_service)
        allow(Instruments::ImportService).to receive(:new).with(nse_service).and_return(nse_import_service)
        allow(nse_import_service).to receive(:call)

        bse_service = instance_double(Instruments::Imports::Exchange::BseService)
        bse_import_service = instance_double(Instruments::ImportService)
        allow(Instruments::Imports::Exchange::BseService).to receive(:new).and_return(bse_service)
        allow(Instruments::ImportService).to receive(:new).with(bse_service).and_return(bse_import_service)
        allow(bse_import_service).to receive(:call)

        upstox_service = instance_double(Instruments::Imports::DataProvider::UpstoxMisService)
        upstox_import_service = instance_double(Instruments::ImportService)
        allow(Instruments::Imports::DataProvider::UpstoxMisService).to receive(:new).and_return(upstox_service)
        allow(Instruments::ImportService).to receive(:new).with(upstox_service).and_return(upstox_import_service)
        allow(upstox_import_service).to receive(:call)
      end

      it 'syncs instruments from Zerodha' do
        zerodha_api_service = instance_double(Zerodha::ApiService)
        allow(Zerodha::ApiService).to receive(:new).with(
          api_key: 'test_api_key',
          access_token: 'test_access_token'
        ).and_return(zerodha_api_service)

        zerodha_instrument_service = instance_double(Instruments::Imports::Broker::ZerodhaService)
        allow(Instruments::Imports::Broker::ZerodhaService).to receive(:new).with(
          api_service: zerodha_api_service
        ).and_return(zerodha_instrument_service)

        zerodha_import_service = instance_double(Instruments::ImportService)
        allow(Instruments::ImportService).to receive(:new).with(zerodha_instrument_service).and_return(zerodha_import_service)
        allow(zerodha_import_service).to receive(:call)

        described_class.new.perform

        expect(zerodha_import_service).to have_received(:call)
      end
    end

    context 'when zerodha API configuration does not exist' do
      before do
        allow(TradingDay).to receive(:open?).and_return(true)

        nse_service = instance_double(Instruments::Imports::Exchange::NseService)
        nse_import_service = instance_double(Instruments::ImportService)
        allow(Instruments::Imports::Exchange::NseService).to receive(:new).and_return(nse_service)
        allow(Instruments::ImportService).to receive(:new).with(nse_service).and_return(nse_import_service)
        allow(nse_import_service).to receive(:call)

        bse_service = instance_double(Instruments::Imports::Exchange::BseService)
        bse_import_service = instance_double(Instruments::ImportService)
        allow(Instruments::Imports::Exchange::BseService).to receive(:new).and_return(bse_service)
        allow(Instruments::ImportService).to receive(:new).with(bse_service).and_return(bse_import_service)
        allow(bse_import_service).to receive(:call)

        upstox_service = instance_double(Instruments::Imports::DataProvider::UpstoxMisService)
        upstox_import_service = instance_double(Instruments::ImportService)
        allow(Instruments::Imports::DataProvider::UpstoxMisService).to receive(:new).and_return(upstox_service)
        allow(Instruments::ImportService).to receive(:new).with(upstox_service).and_return(upstox_import_service)
        allow(upstox_import_service).to receive(:call)
      end

      it 'does not sync instruments from Zerodha' do
        expect(Instruments::Imports::Broker::ZerodhaService).not_to receive(:new)

        described_class.new.perform
      end
    end

    it 'can be enqueued' do
      Sidekiq::Testing.fake! do
        # Clear any existing jobs and locks
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect {
          described_class.perform_async
        }.to change { described_class.jobs.size }.by(1)
      end
    end
  end
end
