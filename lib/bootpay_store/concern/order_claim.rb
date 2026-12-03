require 'erb'

# 반품 · 교환(클레임) — /v1/order/claims
#
# 판매자 처리(승인 · 반려 · 수거 · 재배송 · 입고 · 환불 · 완료)는 Bootpay-Role: supervisor,
# 구매자 대신 부르는 신청 · 철회 · 미리보기는 회원(user_id 또는 user_jwt)을 정해 Bootpay-Role: user 로 보낸다.
# 다른 요청이 먼저 상태를 바꿨으면 400 CLAIM_ALREADY_PROCESSED(11463) — 다시 조회한 뒤 처리한다.
# operator 는 처리한 직원 표시로 Bootpay-Operator 헤더(퍼센트 인코딩)로 간다 — 권한 근거가 아니라 기록용이다.
# @comment_by ehowlsla
# @date: 26-12-03
module BootpayStore::Concern::OrderClaim
  extend ActiveSupport::Concern

  ORDER_CLAIM_ACTIONS = %w[approve reject pickup redeliver received refund complete].freeze

  included do
    # 반품 · 교환 목록 (GET /v1/order/claims)
    # 회원을 정하면 그 회원 것만(user), 안 정하면 몰 전체(supervisor:order_claim_list)
    # status 는 이름(requested 등) · 숫자, 배열이면 콤마로 보낸다
    def order_claims(type: nil, status: nil, search_date_from: nil, search_date_to: nil, order_number: nil,
                     user_id: nil, user_jwt: nil, page: nil, limit: nil, idempotency_key: nil)
      request(
        uri:     'order/claims',
        method:  :get,
        headers: order_claim_headers(order_claim_read_role(user_id, user_jwt), idempotency_key, user_jwt: user_jwt),
        params:  {
                   type:             type,
                   status:           Array(status).join(',').presence,
                   search_date_from: search_date_from,
                   search_date_to:   search_date_to,
                   order_number:     order_number,
                   user_id:          user_id,
                   page:             page,
                   limit:            limit
                 }.compact
      )
    end

    # 반품 · 교환 한 건 (GET /v1/order/claims/:id)
    def order_claim_detail(claim_id:, user_id: nil, user_jwt: nil, idempotency_key: nil)
      request(
        uri:     "order/claims/#{order_claim_path(claim_id)}",
        method:  :get,
        headers: order_claim_headers(order_claim_read_role(user_id, user_jwt), idempotency_key, user_jwt: user_jwt),
        params:  { user_id: user_id }.compact
      )
    end

    # 반품 · 교환 신청 — 구매자 대신 (POST /v1/order/claims, 회원 필수)
    # products: [{ product_id:, product_option_id:, quantity:, requested_product_option_id:(교환) }]
    # 반품은 주문 상태에 따라 즉시 취소로 끝날 수 있다(응답 flow)
    def order_claim_create(type:, order_number:, products: nil, reason_key: nil, reason_text: nil, photos: nil,
                           collect_method: nil, extra_payment_amount: nil, user_id: nil, user_jwt: nil,
                           idempotency_key: nil, **attrs)
      request(
        uri:     'order/claims',
        method:  :post,
        headers: order_claim_headers('user', idempotency_key, user_jwt: user_jwt),
        payload: {
                   type:                 type,
                   order_number:         order_number,
                   products:             products,
                   reason_key:           reason_key,
                   reason_text:          reason_text,
                   photos:               photos,
                   collect_method:       collect_method,
                   extra_payment_amount: extra_payment_amount,
                   user_id:              user_id
                 }.merge(attrs).compact
      )
    end

    # 신청 철회 — 구매자 대신 (PUT /v1/order/claims/:id/withdraw, 회원 필수)
    def order_claim_withdraw(claim_id:, user_id: nil, user_jwt: nil, operator: nil, idempotency_key: nil)
      request(
        uri:     "order/claims/#{order_claim_path(claim_id)}/withdraw",
        method:  :put,
        headers: order_claim_headers('user', idempotency_key, user_jwt: user_jwt, operator: operator),
        payload: { user_id: user_id }.compact
      )
    end

    # 환불 · 교환 차액 미리보기 (POST /v1/order/claims/calculate)
    # 회원을 정하면 신청 전 미리보기(user), 회원 없이 claim_id 를 보내면 판매자 환불 미리보기(supervisor · 조정 3종)
    def order_claim_calculate(claim_id: nil, type: nil, order_number: nil, products: nil, reason_key: nil,
                              deduction_amount: nil, waive_return_fee: nil, final_amount: nil,
                              user_id: nil, user_jwt: nil, idempotency_key: nil)
      role = claim_id.present? && user_id.blank? && user_jwt.blank? ? 'supervisor' : 'user'
      request(
        uri:     'order/claims/calculate',
        method:  :post,
        headers: order_claim_headers(role, idempotency_key, user_jwt: user_jwt),
        payload: {
                   claim_id:         claim_id,
                   type:             type,
                   order_number:     order_number,
                   products:         products,
                   reason_key:       reason_key,
                   deduction_amount: deduction_amount,
                   waive_return_fee: waive_return_fee,
                   final_amount:     final_amount,
                   user_id:          user_id
                 }.compact
      )
    end

    # 판매자 처리 (PUT /v1/order/claims/:id/{approve|reject|pickup|redeliver|received|refund|complete})
    #   approve   반품은 수거 송장(carrier_code · tracking_number)과 함께
    #   reject    reason
    #   pickup    수거 송장 · redeliver 교환 재배송 송장 — carrier_code · tracking_number
    #   received  입고 — received_at
    #   refund    환불 조정 3종 — deduction_amount · waive_return_fee · final_amount (안 보내면 자동 환불)
    #   complete  반품은 자동 환불, 교환은 완료
    BootpayStore::Concern::OrderClaim::ORDER_CLAIM_ACTIONS.each do |action|
      define_method("order_claim_#{action}") do |claim_id:, carrier_code: nil, tracking_number: nil, reason: nil,
                                                 received_at: nil, deduction_amount: nil, waive_return_fee: nil,
                                                 final_amount: nil, operator: nil, idempotency_key: nil|
        request(
          uri:     "order/claims/#{order_claim_path(claim_id)}/#{action}",
          method:  :put,
          headers: order_claim_headers('supervisor', idempotency_key, operator: operator),
          payload: {
                     carrier_code:     carrier_code,
                     tracking_number:  tracking_number,
                     reason:           reason,
                     received_at:      received_at,
                     deduction_amount: deduction_amount,
                     waive_return_fee: waive_return_fee,
                     final_amount:     final_amount
                   }.compact
        )
      end
    end

    private

    def order_claim_read_role(user_id, user_jwt)
      user_id.present? || user_jwt.present? ? 'user' : 'supervisor'
    end

    def order_claim_path(claim_id)
      ERB::Util.url_encode(claim_id.to_s.strip)
    end

    # 헤더 값은 ASCII 만 안전하다 — 한글 이름은 퍼센트 인코딩해 보낸다(서버가 되돌려 읽는다)
    def order_claim_headers(role, idempotency_key, user_jwt: nil, operator: nil)
      {
        'Idempotency-Key'  => idempotency_key.presence || SecureRandom.uuid,
        'Bootpay-Role'     => role,
        'Bootpay-User-JWT' => user_jwt.presence,
        'Bootpay-Operator' => operator.present? ? ERB::Util.url_encode(operator.to_s) : nil
      }.compact
    end
  end
end
