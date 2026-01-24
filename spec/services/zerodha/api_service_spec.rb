require 'rails_helper'

RSpec.describe Zerodha::ApiService do
  let(:api_key) { 'test_api_key' }
  let(:access_token) { 'test_access_token' }

  subject { described_class.new(api_key: api_key, access_token: access_token) }

  describe '#instruments' do
    context 'when request succeeds' do
      before do
        stub_request(:get, "https://api.kite.trade/instruments")
          .with(headers: { 'Authorization' => "token #{api_key}:#{access_token}" })
          .to_return(status: 200, body: 'csv_data')
      end

      it 'returns success response' do
        subject.instruments

        expect(subject.response[:status]).to eq('success')
        expect(subject.response[:data]).to eq('csv_data')
      end

      it 'returns nil from method' do
        expect(subject.instruments).to be_nil
      end
    end

    context 'when request fails' do
      before do
        stub_request(:get, "https://api.kite.trade/instruments")
          .to_return(status: 500, body: 'Server Error')
      end

      it 'returns failed response' do
        subject.instruments

        expect(subject.response[:status]).to eq('failed')
        expect(subject.response[:message]).to include('Unable to fetch instruments')
      end
    end
  end

  describe '#historical_data' do
    let(:params) do
      {
        instrument_token: '123456',
        interval: 'day',
        from: Time.zone.local(2024, 1, 1),
        to: Time.zone.local(2024, 1, 31),
        oi: 0
      }
    end

    context 'when request succeeds' do
      let(:response_body) do
        { status: 'success', data: { candles: [ [ Time.now.to_s, 100, 110, 90, 105, 1000 ] ] } }.to_json
      end

      before do
        stub_request(:get, %r{https://api.kite.trade/instruments/historical/123456/day})
          .to_return(status: 200, body: response_body)
      end

      it 'returns parsed JSON response' do
        subject.historical_data(**params)

        expect(subject.response[:status]).to eq('success')
        expect(subject.response[:data][:candles]).to be_present
      end
    end

    context 'when request fails' do
      before do
        stub_request(:get, %r{https://api.kite.trade/instruments/historical/123456/day})
          .to_return(status: 500, body: 'Server Error')
      end

      it 'returns failed response' do
        subject.historical_data(**params)

        expect(subject.response[:status]).to eq('failed')
      end
    end
  end

  describe '#quote_ltp' do
    context 'when request succeeds' do
      let(:response_body) { { status: 'success', data: { 'NSE:RELIANCE' => { last_price: 2500.0 } } }.to_json }

      before do
        stub_request(:get, "https://api.kite.trade/quote/ltp?i=NSE:RELIANCE")
          .to_return(status: 200, body: response_body)
      end

      it 'returns quote data' do
        subject.quote_ltp(i: 'NSE:RELIANCE')

        expect(subject.response[:status]).to eq('success')
      end
    end
  end

  describe '#quote' do
    context 'when request succeeds' do
      let(:response_body) { { status: 'success', data: { 'NSE:RELIANCE' => { last_price: 2500.0, volume: 1000000 } } }.to_json }

      before do
        stub_request(:get, "https://api.kite.trade/quote?i=NSE:RELIANCE")
          .to_return(status: 200, body: response_body)
      end

      it 'returns quote data' do
        subject.quote(i: 'NSE:RELIANCE')

        expect(subject.response[:status]).to eq('success')
      end
    end
  end

  describe '#place_order' do
    let(:params) do
      {
        variety: 'regular',
        exchange: 'NSE',
        tradingsymbol: 'RELIANCE',
        transaction_type: 'BUY',
        quantity: 1,
        product: 'CNC',
        order_type: 'MARKET'
      }
    end

    context 'when request succeeds' do
      let(:response_body) { { status: 'success', data: { order_id: '123456789' } }.to_json }

      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(status: 200, body: response_body)
      end

      it 'returns order response' do
        subject.place_order(params)

        expect(subject.response[:status]).to eq('success')
        expect(subject.response[:data][:order_id]).to eq('123456789')
      end
    end

    context 'when request fails' do
      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(status: 400, body: { status: 'error', message: 'Insufficient funds' }.to_json)
      end

      it 'returns failed response' do
        subject.place_order(params)

        expect(subject.response[:status]).to eq('failed')
      end
    end
  end

  describe '#get_all_orders' do
    context 'when request succeeds' do
      let(:response_body) { { status: 'success', data: [ { order_id: '123' }, { order_id: '456' } ] }.to_json }

      before do
        stub_request(:get, "https://api.kite.trade/orders")
          .to_return(status: 200, body: response_body)
      end

      it 'returns orders list' do
        subject.get_all_orders

        expect(subject.response[:status]).to eq('success')
        expect(subject.response[:data].length).to eq(2)
      end
    end
  end

  describe '#get_order_detail' do
    context 'when request succeeds' do
      let(:response_body) { { status: 'success', data: [ { order_id: '123', status: 'COMPLETE' } ] }.to_json }

      before do
        stub_request(:get, "https://api.kite.trade/orders/123")
          .to_return(status: 200, body: response_body)
      end

      it 'returns order detail' do
        subject.get_order_detail('123')

        expect(subject.response[:status]).to eq('success')
      end
    end
  end

  describe '#modify_order' do
    let(:params) { { variety: 'regular', order_id: '123', quantity: 2 } }

    context 'when request succeeds' do
      let(:response_body) { { status: 'success', data: { order_id: '123' } }.to_json }

      before do
        stub_request(:put, "https://api.kite.trade/orders/regular/123")
          .to_return(status: 200, body: response_body)
      end

      it 'returns modified order response' do
        subject.modify_order(params)

        expect(subject.response[:status]).to eq('success')
      end
    end
  end

  describe '#cancel_order' do
    let(:params) { { variety: 'regular', order_id: '123' } }

    context 'when request succeeds' do
      let(:response_body) { { status: 'success', data: { order_id: '123' } }.to_json }

      before do
        stub_request(:delete, "https://api.kite.trade/orders/regular/123")
          .to_return(status: 200, body: response_body)
      end

      it 'returns cancelled order response' do
        subject.cancel_order(params)

        expect(subject.response[:status]).to eq('success')
      end
    end
  end

  describe '#get_positions' do
    context 'when request succeeds' do
      let(:response_body) { { status: 'success', data: { net: [], day: [] } }.to_json }

      before do
        stub_request(:get, "https://api.kite.trade/portfolio/positions")
          .to_return(status: 200, body: response_body)
      end

      it 'returns positions' do
        subject.get_positions

        expect(subject.response[:status]).to eq('success')
      end
    end
  end

  describe '#user_equity_margins' do
    context 'when request succeeds' do
      let(:response_body) { { status: 'success', data: { available: { cash: 100000 } } }.to_json }

      before do
        stub_request(:get, "https://api.kite.trade/user/margins/equity")
          .to_return(status: 200, body: response_body)
      end

      it 'returns margin data' do
        subject.user_equity_margins

        expect(subject.response[:status]).to eq('success')
      end
    end
  end

  describe '#orders_charges' do
    let(:params) { [ { exchange: 'NSE', tradingsymbol: 'RELIANCE', quantity: 1 } ] }

    context 'when request succeeds' do
      let(:response_body) { { status: 'success', data: { charges: [] } }.to_json }

      before do
        stub_request(:post, "https://api.kite.trade/charges/orders")
          .to_return(status: 200, body: response_body)
      end

      it 'returns charges data' do
        subject.orders_charges(params)

        expect(subject.response[:status]).to eq('success')
      end
    end
  end

  describe '#get_holdings' do
    context 'when request succeeds' do
      let(:response_body) { { status: 'success', data: [ { tradingsymbol: 'RELIANCE', quantity: 10 } ] }.to_json }

      before do
        stub_request(:get, "https://api.kite.trade/portfolio/holdings")
          .to_return(status: 200, body: response_body)
      end

      it 'returns holdings' do
        subject.get_holdings

        expect(subject.response[:status]).to eq('success')
      end
    end
  end

  describe 'error logging' do
    before do
      stub_request(:get, "https://api.kite.trade/instruments")
        .to_return(status: 500, body: 'Server Error')
    end

    it 'logs API errors' do
      expect(Rails.logger).to receive(:error).with(/Zerodha API Error/)

      subject.instruments
    end
  end
end
