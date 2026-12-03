module BootpayStore::Concern::Rest
  extend ActiveSupport::Concern

  included do
    private

    # 요청 경로에 맞는 API 기본 주소.
    # @comment_by Claude (alfred)
    # @date: 26-09-18
    # 알림톡 API 는 26-09-18 부터 커머스 API(api.bootapi.com/v1)가 아니라 메시지 API(message.bootapi.com, /v1 없음)가 받는다.
    #   경로·파라미터·응답은 그대로이고 호스트만 다르다 — 그래서 알림톡 메서드는 고치지 않고 여기서 주소만 가른다.
    #   옛 주소(/alimtalk/*)는 410 으로 응답한다.
    def api_base_url(uri)
      table = uri.to_s.sub(%r{\A/}, '').start_with?('alimtalk') ? BootpayStore::RestClient::MESSAGE_API : BootpayStore::RestClient::API
      table[@mode.to_sym]
    end

    # 경로 조각이 빈 요청을 막는다.
    # @comment_by Claude (alfred)
    # @date: 26-11-16
    # 빈 id 로 상세 메서드를 부르면 "orders/" 처럼 / 로 끝나거나 "orders//purchases" 처럼 // 가 생겨
    # 서버가 목록이나 다른 엔드포인트로 라우팅한다(오류 없이 엉뚱한 응답). 이런 요청은 보내지 않고 실패 응답을 돌려준다.
    def blank_path_segment?(uri)
      path = uri.to_s.split('?').first.to_s.sub(%r{\A/}, '')
      path.empty? || path.end_with?('/') || path.include?('//')
    end

    # HTTP Request 기본 Method
    # Comment by Gosomi
    # Date: 2021-05-21
    def request(method: :post, uri:, payload: {}, headers: {}, params: nil)
      # @date: 26-11-16 경로 id 가 비면 요청하지 않는다(blank_path_segment? 참고).
      return BootpayStore::Response.new(false, message: "요청 경로에 빈 id 가 있습니다: #{uri}") if blank_path_segment?(uri)
      response = HTTP.headers(
        {
          Authorization:       @token.present? ? "Bearer #{@token}" : "Basic #{basic_authentification}",
          content_type:        'application/json',
          accept:              'application/json',
          bootpay_api_version: @api_version,
          bootpay_sdk_version: Bootpay::V2_VERSION,
          bootpay_sdk_type:    '300'
        }.merge!(headers).compact
      ).send(
        method.to_sym,
        [api_base_url(uri), uri].join('/'),
        json:   payload,
        params: params
      )
      BootpayStore::Response.new(
        response.status.to_i == 200,
        JSON.parse(response.body.to_s, symbolize_names: true)
      )
    rescue Exception => e
      BootpayStore::Response.new(
        false,
        message:   "부트페이 API 서버와의 통신이 실패하였습니다. 오류 메세지: #{e.message}",
        backtrace: e.backtrace.join("\n")
      )
    end

    # JSON 이 아닌 본문(CSV 등)을 파싱하지 않고 그대로 받는다.
    # @comment_by Claude (alfred)
    # @date: 26-08-27
    # ⚠️ 공용 request 는 응답을 무조건 JSON.parse 하므로, CSV 를 돌려주는 엔드포인트
    #    (알림톡 템플릿 내보내기 format=csv)에서는 파싱 실패가 rescue 로 흘러
    #    **"부트페이 API 서버와의 통신이 실패하였습니다"** 라는 틀린 메시지로 보고된다.
    #    실제로는 성공한 요청이라 그대로 두면 원인을 못 찾는다. 그래서 원문 경로를 따로 둔다.
    # 성공 시 data 는 { body: '<원문 문자열>', content_type: '...' } 다.
    def request_raw(uri:, method: :get, params: nil, headers: {})
      # @date: 26-11-16 경로 id 가 비면 요청하지 않는다(blank_path_segment? 참고).
      return BootpayStore::Response.new(false, message: "요청 경로에 빈 id 가 있습니다: #{uri}") if blank_path_segment?(uri)
      response = HTTP.headers(
        {
          Authorization:       @token.present? ? "Bearer #{@token}" : "Basic #{basic_authentification}",
          accept:              '*/*',
          bootpay_api_version: @api_version,
          bootpay_sdk_version: Bootpay::V2_VERSION,
          bootpay_sdk_type:    '300'
        }.merge!(headers).compact
      ).send(
        method.to_sym,
        [api_base_url(uri), uri].join('/'),
        params: params
      )
      # @date: 26-12-03 headers(이름 소문자) 추가 — CSV 내려받기의 쪽 정보(x-total-count · x-page · x-limit · x-next-page)
      BootpayStore::Response.new(
        response.status.to_i == 200,
        body:         response.body.to_s,
        content_type: response.headers['Content-Type'].to_s,
        headers:      response.headers.to_h.transform_keys { |key| key.to_s.downcase }
      )
    rescue Exception => e
      BootpayStore::Response.new(
        false,
        message:   "부트페이 API 서버와의 통신이 실패하였습니다. 오류 메세지: #{e.message}",
        backtrace: e.backtrace.join("\n")
      )
    end

    # multipart/form-data 전송 (파일 업로드용)
    # @comment_by Claude (alfred)
    # @date: 26-08-14
    # ⚠️ content_type 을 명시하지 않는다. 명시하면 HTTP.rb 가 붙이는 boundary 가 사라져 본문이 깨진다.
    #    (Node SDK 는 인터셉터가 Content-Type 을 덮어써 본문이 null 로 전송되는 버그가 있다 — 같은 함정)
    # 기존 request 는 json: 고정이라 손대지 않고 별도 메서드로 둔다.
    def post_multipart(uri:, form: {}, headers: {})
      response = HTTP.headers(
        {
          Authorization:       @token.present? ? "Bearer #{@token}" : "Basic #{basic_authentification}",
          accept:              'application/json',
          bootpay_api_version: @api_version,
          bootpay_sdk_version: Bootpay::V2_VERSION,
          bootpay_sdk_type:    '300'
        }.merge!(headers).compact
      ).post(
        [api_base_url(uri), uri].join('/'),
        form: form
      )
      BootpayStore::Response.new(
        response.status.to_i == 200,
        JSON.parse(response.body.to_s, symbolize_names: true)
      )
    rescue Exception => e
      BootpayStore::Response.new(
        false,
        message:   "부트페이 API 서버와의 통신이 실패하였습니다. 오류 메세지: #{e.message}",
        backtrace: e.backtrace.join("\n")
      )
    end

    # multipart form 값 정규화 — 파일은 FormData::File 로, 나머지는 문자열로.
    # 파일은 경로(String)·IO·HTTP::FormData::File 셋 다 받는다.
    # @comment_by Claude (alfred)
    # @date: 26-08-14
    def multipart_file(value)
      return value if value.is_a?(HTTP::FormData::File)
      HTTP::FormData::File.new(value)
    end

    def multipart_value(value)
      case value
      when Array, Hash then value.to_json
      when TrueClass, FalseClass then value.to_s
      else value.to_s
      end
    end

    # basic authenticate 추가
    # Comment by GOSOMI
    # @date: 2026-02-20
    def basic_authentification
      Base64.strict_encode64("#{@client_key}:#{@secret_key}")
    end
  end
end