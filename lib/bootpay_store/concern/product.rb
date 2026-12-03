module BootpayStore::Concern::Product
  extend ActiveSupport::Concern

  included do
    # 상품 목록을 조회한다 (V1 Mall API)
    # Comment by Codex
    # @date: 2026-02-23
    # @date: 26-08-14 ⚠️ keyword 는 서버(v1/products_controller#index)가 읽지 않는다.
    #   컨트롤러는 page/limit/category_id/ex_uid/sort 만 사용 — keyword 를 보내도 조용히 무시된다.
    #   하위호환 때문에 인자는 남겨두되, 검색이 필요하면 서버 지원 추가가 선행되어야 한다.
    # @date: 26-08-26 ex_uid 인자 추가. 컨트롤러가 params[:ex_uid] 를 읽는데 SDK 에 인자가 없어
    #   외부 UID 로 상품을 찾을 수 없었다.
    def products(page: 1, limit: 20, category_id: nil, ex_uid: nil, sort: nil, keyword: nil,
                 user_jwt: nil, idempotency_key: nil)
      request(
        uri:     'products',
        method:  :get,
        headers: {
                   'Idempotency-Key'  => idempotency_key.presence || SecureRandom.uuid,
                   'Bootpay-User-JWT' => user_jwt
                 }.compact,
        params:  {
                   page:        page,
                   limit:       limit,
                   category_id: category_id,
                   ex_uid:      ex_uid,
                   sort:        sort,
                   keyword:     keyword
                 }.compact
      )
    end

    # 상품 상세를 조회한다 (V1 Mall API)
    # Comment by Codex
    # @date: 2026-02-23
    def product_detail(product_id:, user_jwt: nil, idempotency_key: nil)
      request(
        uri:     "products/#{product_id}",
        method:  :get,
        headers: {
                   'Idempotency-Key'  => idempotency_key.presence || SecureRandom.uuid,
                   'Bootpay-User-JWT' => user_jwt
                 }.compact
      )
    end

    # 상품 정보를 가져온다
    # Comment by GOSOMI
    # @date: 2025-10-10
    # @date: 26-08-14 product_detail 과 uri·동작이 같다(차이는 user_jwt 인자 유무).
    #   중복이지만 기존 사용자가 있을 수 있어 제거하지 않는다 — 신규 코드는 product_detail 을 쓸 것.
    # @date: 26-08-26 user_jwt 를 여기에도 추가했다. 매뉴얼이 GET /v1/products/:id 에 user_jwt 를
    #   안내하는데 이 메서드만 헤더를 안 보내 회원 컨텍스트 조회가 안 됐다. 이제 product_detail 과 동작이 같다.
    def lookup_product(product_id:, user_jwt: nil, idempotency_key: nil)
      request(
        uri:     "products/#{product_id}",
        method:  :get,
        headers: {
          'Idempotency-Key'  => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-User-JWT' => user_jwt
        }.compact
      )
    end

    # 상품을 등록한다 (POST /v1/products)
    # @comment_by Claude (alfred)
    # @date: 26-08-14
    # images 가 있으면 multipart, 없으면 JSON 으로 보낸다.
    # 컨트롤러가 읽는 필드는 _product_params 참조 — 여기 명시하지 않은 값도 attrs 로 그대로 전달된다.
    # @date: 26-12-03 attrs 의 images(주소 배열)는 이 몰 저장소 주소(product_images_upload 응답)만 받는다 —
    #   외부 주소는 422 PRODUCT_IMAGE_URL_NOT_ALLOWED(1521). options(옵션 배열)는 JSON 본문으로만 보낸다 —
    #   multipart(images 파일)에서는 문자열로 직렬화돼 400 이다. 옵션이 있으면 이미지를 먼저 올려 주소로 넣는다.
    #   options: [{ product_option_id:(기존), type:(1 선택형 · 2 추가형), keys: [], name: [], price:, stock:(새 옵션만), sku:, status: }]
    #   — 목록 그대로 맞추는 전량 대체, 빈 배열이면 옵션 해제. 기존 옵션 재고는 product_stock_update 로 바꾼다
    # @date: 26-11-02 Bootpay-Role manager → user. 서버 스코프는 user:product_create/update/delete/status 뿐이라
    #   manager 로 보내면 manager:product_* 를 찾다 401 API_ROLE_NOT_SUPPORT(-50) 로 막혔다 (수정·삭제·상태변경도 같다)
    def product_create(name:, display_price: nil, desc: nil, content: nil, category_id: nil,
                       type: nil, stock: nil, status_sale: nil, status_display: nil,
                       use_subscription: nil, subscription_setting_id: nil,
                       images: nil, save_by: nil, idempotency_key: nil, **attrs)
      payload = {
        name:                    name,
        display_price:           display_price,
        desc:                    desc,
        content:                 content,
        category_id:             category_id,
        type:                    type,
        stock:                   stock,
        status_sale:             status_sale,
        status_display:          status_display,
        use_subscription:        use_subscription,
        subscription_setting_id: subscription_setting_id,
        save_by:                 save_by
      }.merge(attrs).compact

      headers = {
        'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
        'Bootpay-Role'    => 'user'
      }

      if images.present?
        form = payload.each_with_object({}) { |(k, v), h| h[k.to_s] = multipart_value(v) }
        Array(images).each_with_index { |image, i| form["images[#{i}]"] = multipart_file(image) }
        post_multipart(uri: 'products', form: form, headers: headers)
      else
        request(uri: 'products', method: :post, headers: headers, payload: payload)
      end
    end

    # 상품을 수정한다 (PUT /v1/products/:id)
    # @comment_by Claude (alfred)
    # @date: 26-08-14
    # 바뀐 값만 보내면 된다. category_id 는 키 존재 여부로 '해제 의사'를 판별하므로 주의.
    # @date: 26-11-02 Bootpay-Role manager → user (product_create 주석 참고)
    def product_update(product_id:, name: nil, display_price: nil, desc: nil, content: nil,
                       category_id: nil, stock: nil, status_sale: nil, status_display: nil,
                       save_by: nil, idempotency_key: nil, **attrs)
      request(
        uri:     "products/#{product_id}",
        method:  :put,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-Role'    => 'user'
        },
        payload: {
                   name:           name,
                   display_price:  display_price,
                   desc:           desc,
                   content:        content,
                   category_id:    category_id,
                   stock:          stock,
                   status_sale:    status_sale,
                   status_display: status_display,
                   save_by:        save_by
                 }.merge(attrs).compact
      )
    end

    # 상품을 삭제한다 (DELETE /v1/products/:id)
    # @comment_by Claude (alfred)
    # @date: 26-08-14
    # @date: 26-11-02 Bootpay-Role manager → user (product_create 주석 참고)
    def product_delete(product_id:, idempotency_key: nil)
      request(
        uri:     "products/#{product_id}",
        method:  :delete,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-Role'    => 'user'
        }
      )
    end

    # 상품 판매/노출 상태를 변경한다 (PUT /v1/products/:id/status)
    # @comment_by Claude (alfred)
    # @date: 26-08-14
    # 컨트롤러 _status_params 기준. 재고(stock)는 여기가 아니라 product_update 로 바꾼다.
    # @date: 26-11-02 Bootpay-Role manager → user (product_create 주석 참고)
    def product_status(product_id:, status_sale: nil, status_display: nil, status_frozen: nil,
                       status_review: nil, use_display_period: nil, display_start_at: nil, display_end_at: nil,
                       use_sale_period: nil, sale_start_at: nil, sale_end_at: nil,
                       idempotency_key: nil, **attrs)
      request(
        uri:     "products/#{product_id}/status",
        method:  :put,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
          'Bootpay-Role'    => 'user'
        },
        payload: {
                   status_sale:        status_sale,
                   status_display:     status_display,
                   status_frozen:      status_frozen,
                   status_review:      status_review,
                   use_display_period: use_display_period,
                   display_start_at:   display_start_at,
                   display_end_at:     display_end_at,
                   use_sale_period:    use_sale_period,
                   sale_start_at:      sale_start_at,
                   sale_end_at:        sale_end_at
                 }.merge(attrs).compact
      )
    end

    # 상품 이미지 올리기 (POST /v1/products/images, multipart images[]) → data: { urls: [] }
    # 돌려준 주소를 상품 등록 · 수정의 images 와 상세 설명(content)에 넣는다. 한 번에 20장 · 한 장 10MB.
    # images 는 파일 경로(String) · IO · HTTP::FormData::File 배열. user:product_update 권한.
    # @comment_by ehowlsla
    # @date: 26-12-03
    def product_images_upload(images:, idempotency_key: nil)
      form = {}
      Array(images).each_with_index { |image, i| form["images[#{i}]"] = multipart_file(image) }
      post_multipart(uri: 'products/images', form: form, headers: product_write_headers(idempotency_key))
    end

    # 운영자 상품 목록 (GET /v1/products?view=all) — 숨김 · 판매중지 · 임시저장 상품까지 상태 필터와 함께.
    # user:product_list 와 user:product_status 권한이 필요하다. sort: 'stock' 이면 재고 적은순
    # @comment_by ehowlsla
    # @date: 26-12-03
    def products_operator(page: nil, limit: nil, keyword: nil, category_id: nil, sort: nil, status_sale: nil,
                          status_display: nil, stock_zero: nil, save_status: nil, idempotency_key: nil)
      request(
        uri:     'products',
        method:  :get,
        headers: product_write_headers(idempotency_key),
        params:  product_operator_params(page: page, limit: limit, keyword: keyword, category_id: category_id, sort: sort,
                                         status_sale: status_sale, status_display: status_display,
                                         stock_zero: stock_zero, save_status: save_status).merge(view: 'all')
      )
    end

    # 운영자 상품 상세 (GET /v1/products/:id?view=all) — 숨김 · 임시저장 · 심사 중 상품도 연다
    def product_operator_detail(product_id:, idempotency_key: nil)
      request(uri: "products/#{product_id}", method: :get, headers: product_write_headers(idempotency_key), params: { view: 'all' })
    end

    # 상품 CSV 내려받기 (GET /v1/products/export) — 운영자 목록과 같은 조건 · 권한, 한 쪽 기본 · 최대 500건
    # data: { body:, content_type:, headers: } — 쪽 정보는 headers 의 x-total-count · x-page · x-limit · x-next-page
    def product_export(page: nil, limit: nil, keyword: nil, category_id: nil, sort: nil, status_sale: nil,
                       status_display: nil, stock_zero: nil, save_status: nil, idempotency_key: nil)
      request_raw(
        uri:     'products/export',
        headers: product_write_headers(idempotency_key),
        params:  product_operator_params(page: page, limit: limit, keyword: keyword, category_id: category_id, sort: sort,
                                         status_sale: status_sale, status_display: status_display,
                                         stock_zero: stock_zero, save_status: save_status)
      )
    end

    # 상품 · 옵션 재고 조회 (GET /v1/products/:id/stock) — 옵션 재고 · sku 를 내린다(공개 상세에는 없다)
    def product_stock(product_id:, idempotency_key: nil)
      request(uri: "products/#{product_id}/stock", method: :get, headers: product_write_headers(idempotency_key))
    end

    # 상품 · 옵션 재고 수정 (PUT /v1/products/:id/stock) — 서버가 원자 연산으로 쓴다(주문 차감과 겹쳐도 안전)
    # items: [{ product_option_id: 또는 sku: (둘 다 없으면 상품 본체), stock:(맞춤) 또는 quantity:(더하기 · 빼기) }] — 200줄까지
    def product_stock_update(product_id:, items:, reason: nil, idempotency_key: nil)
      request(
        uri:     "products/#{product_id}/stock",
        method:  :put,
        headers: product_write_headers(idempotency_key),
        payload: { items: items, reason: reason }.compact
      )
    end

    private

    def product_write_headers(idempotency_key)
      {
        'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid,
        'Bootpay-Role'    => 'user'
      }
    end

    def product_operator_params(page:, limit:, keyword:, category_id:, sort:, status_sale:, status_display:, stock_zero:, save_status:)
      {
        page:           page,
        limit:          limit,
        keyword:        keyword,
        category_id:    category_id,
        sort:           sort,
        status_sale:    status_sale.nil? ? nil : status_sale.to_s,
        status_display: status_display.nil? ? nil : status_display.to_s,
        stock_zero:     stock_zero ? 'true' : nil,
        save_status:    save_status
      }.compact
    end
  end
end
