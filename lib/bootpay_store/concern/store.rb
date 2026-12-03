module BootpayStore::Concern::Store
  extend ActiveSupport::Concern

  included do
    # 가맹점 기본 정보를 조회한다 (/v1/store)
    # Comment by Codex
    # @date: 2026-02-23
    def get_store(idempotency_key: nil)
      request(
        uri:     'store',
        method:  :get,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid
        }
      )
    end

    # 가맹점 상세 정보를 조회한다 (/v1/store/detail)
    # Comment by Codex
    # @date: 2026-02-23
    def get_store_detail(idempotency_key: nil)
      request(
        uri:     'store/detail',
        method:  :get,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid
        }
      )
    end

    # 몰이 게시한 이용약관 · 개인정보처리방침 (GET /v1/store/policies) → data: { list: [] }
    # 운영 중이 아닌 몰은 422 MALL_INACTIVE(4501)
    # @comment_by ehowlsla
    # @date: 26-12-03
    def get_store_policies(idempotency_key: nil)
      request(
        uri:     'store/policies',
        method:  :get,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid
        }
      )
    end

    # 쇼핑몰 화면 디자인 값 — 테마 · 강조색 · 글자 크기 · 모서리 · 상세 테마 (GET /v1/store/design)
    # 운영 중이 아닌 몰은 422 MALL_INACTIVE(4501)
    # @comment_by ehowlsla
    # @date: 26-12-03
    def get_store_design(idempotency_key: nil)
      request(
        uri:     'store/design',
        method:  :get,
        headers: {
          'Idempotency-Key' => idempotency_key.presence || SecureRandom.uuid
        }
      )
    end
  end
end
