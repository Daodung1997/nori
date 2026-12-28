<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_map_settings_title">
          {{ bi(
            '🧭 Cấu hình Bản đồ, Vị trí Xe & Định tuyến Tắc đường / Ngập úng',
            '🧭 地図・車両GPS・渋滞／冠水ルートエンジン設定',
            '🧭 Map, Vehicle GPS & Traffic / Flood Routing Engine'
          ) }}
        </h1>
      </div>
      <div class="spacer" />
      <button
        type="button"
        class="btn"
        data-testid="btn_test_map_route"
        :disabled="testingRoute || loading"
        @click="runLiveRouteProbe(false)"
      >
        <Loader2 v-if="testingRoute" class="w-4 h-4 animate-spin shrink-0" />
        <Activity v-else class="w-4 h-4 shrink-0" />
        <span>{{ bi('Kiểm tra Tuyến Thực tế', 'ルート疎通テスト', 'Test Active Engine') }}</span>
      </button>
      <button
        type="button"
        class="btn btn-primary"
        data-testid="btn_save_map_settings"
        :disabled="saving || loading"
        @click="saveConfig"
      >
        <Loader2 v-if="saving" class="w-4 h-4 animate-spin shrink-0" />
        <Save v-else class="w-4 h-4 shrink-0" />
        <span>{{ saving ? bi('Đang lưu...', '保存中...', 'Saving...') : bi('Lưu Cấu hình Bản đồ', '設定を保存', 'Save Map Settings') }}</span>
      </button>
    </div>

    <!-- 1. Top 4 KPI Status Cards -->
    <div class="nr-stat-grid cols-4 mb-4" data-testid="grid_map_engine_kpis">
      <div
        class="nr-stat-card"
        :class="form.engine_mode === 'HYBRID_SMART_PA3' ? 'tone-primary' : 'tone-emerald'"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Chế độ Định tuyến Đang chạy', '稼働中ルートモード', 'Active Routing Mode') }}</div>
          <span class="nr-stat-icon bg-blue-50 text-blue-600 border-blue-200/80">
            <Compass class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="text-[13.5px] font-extrabold text-[#0F172A] truncate" data-testid="kpi_map_active_mode">
            {{ form.engine_mode === 'HYBRID_SMART_PA3'
              ? bi('🚀 Option 2 · Hybrid Thông Minh (PA3)', '🚀 Option 2 · スマートHybrid', '🚀 Option 2 · Smart Hybrid (PA3)')
              : bi('🟢 Option 1 · Mặc định OSM / OSRM', '🟢 Option 1 · 標準 OSM / OSRM', '🟢 Option 1 · Default OSM / OSRM')
            }}
          </div>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="text-slate-500 truncate">
              {{ isPeakNow
                ? bi('⏰ Hiện đang trong khung giờ cao điểm', '⏰ 現在ピーク時間帯', '⏰ Currently in Peak Window')
                : bi('🌤️ Hiện ngoài giờ cao điểm', '🌤️ 現在オフピーク時間', '🌤️ Off-Peak Window')
              }}
            </span>
          </div>
        </div>
      </div>

      <div class="nr-stat-card tone-slate">
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Nguồn Lấy Vị trí GPS Xe', '車両GPS取得ソース', 'Vehicle GPS Source') }}</div>
          <span class="nr-stat-icon bg-teal-50 text-teal-700 border-teal-200/80">
            <Navigation class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="text-[13.5px] font-extrabold text-teal-800 truncate">
            {{ form.gps_source_mode === 'OBD_BLACKBOX_HYBRID'
              ? bi('📡 Hộp đen GPS Xe + App Tài xế', '📡 車載OBD GPS + 運転手アプリ', '📡 OBD Blackbox + Driver App')
              : bi('📱 GPS App Tài xế + Nội suy tuyến', '📱 運転手アプリGPS + 路線補間', '📱 Driver App GPS + Road Snap')
            }}
          </div>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <NuxtLink to="/vehicles" class="text-[11.5px] font-bold text-teal-700 hover:underline">
              {{ bi(`Gắn IMEI từng xe (${obdLinkedVehicleCount}/${fleetVehicleCount}) →`, `車両別IMEI設定 (${obdLinkedVehicleCount}/${fleetVehicleCount}) →`, `Per-Vehicle IMEI (${obdLinkedVehicleCount}/${fleetVehicleCount}) →`) }}
            </NuxtLink>
            <span class="nr-stat-pill bg-teal-50 text-teal-700 border-teal-200">
              {{ fleetVehicleCount }} {{ bi('xe', '台', 'cars') }}
            </span>
          </div>
        </div>
      </div>

      <div
        class="nr-stat-card"
        :class="configuredKeysCount === 3 ? 'tone-emerald' : 'tone-amber'"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Kết nối API Tắc & Ngập Tự động', '渋滞・冠水API連携', 'Traffic & Flood API Keys') }}</div>
          <span class="nr-stat-icon bg-amber-50 text-amber-700 border-amber-200/80">
            <CloudRain class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span class="nr-stat-val text-[#0F172A]">{{ configuredKeysCount }}/3</span>
            <span class="nr-stat-unit">API Key</span>
          </div>
          <span class="nr-stat-pill bg-emerald-50 text-emerald-700 border-emerald-200">
            {{ form.auto_fallback_osm ? 'Safe Fallback ON' : 'Strict' }}
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row text-[11px] text-slate-600">
            <span>Vietmap: <b>{{ hasVietmapKey ? '✔' : '—' }}</b></span>
            <span>Google: <b>{{ hasGoogleKey ? '✔' : '—' }}</b></span>
            <span>TomTom: <b>{{ hasTomtomKey ? '✔' : '—' }}</b></span>
          </div>
        </div>
      </div>

      <div class="nr-stat-card tone-primary">
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Dự toán Chi phí Map / Tháng', '月間マップ費用試算', 'Est. Monthly Map Cost') }}</div>
          <span class="nr-stat-icon bg-indigo-50 text-indigo-700 border-indigo-200/80">
            <Coins class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="text-[15px] font-extrabold text-[#1E3A8A]" data-testid="kpi_map_est_cost">
            {{ form.engine_mode === 'LEGACY_OSM_OSRM'
              ? '0 VNĐ / tháng'
              : formatVnd(calcSmartHybridCostVnd(simFleetSize)) + ' / tháng'
            }}
          </div>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row">
            <span class="text-slate-500">
              {{ bi(`Tính theo quy mô ${simFleetSize} xe`, `${simFleetSize}台規模で試算`, `For ${simFleetSize} vehicles`) }}
            </span>
          </div>
        </div>
      </div>
    </div>

    <!-- 2. Two Core Selectable Business Options (Option 1 vs Option 2) -->
    <div class="card card-pad mb-4">
      <div class="flex flex-wrap items-center justify-between gap-2 mb-3">
        <div>
          <div class="font-extrabold text-[15.5px] text-[#0F172A]">
            {{ bi(
              '1. Chọn Chế độ Vận hành Bản đồ & Đánh giá Đường đi Ô tô',
              '1. 地図・車両位置および最適ルート評価モードの選択',
              '1. Select Fleet Map, Vehicle Tracking & Route Optimization Mode'
            ) }}
          </div>
          <div class="text-[12.5px] text-slate-500">
            {{ bi(
              'Chuyển đổi tức thì giữa chế độ Miễn phí hiện tại và chế độ Hybrid Thông Minh (Vietmap + Google Routes + TomTom Ngập/Tắc tự động).',
              '現在の無料OSMモードとスマートHybridモード（Vietmap + Google Routes + TomTom自動冠水検知）を即座に切り替えられます。',
              'Switch seamlessly between the current zero-cost OSM/OSRM mode and Smart Hybrid mode (Vietmap + Google Routes + TomTom Flood/Traffic).'
            ) }}
          </div>
        </div>
      </div>

      <div class="grid grid-cols-1 lg:grid-cols-2 gap-3.5">
        <!-- OPTION 1: KEEP AS CURRENT -->
        <div
          role="button"
          tabindex="0"
          data-testid="opt_map_mode_legacy"
          class="rounded-xl border-2 p-4 transition-all cursor-pointer flex flex-col justify-between gap-3"
          :class="form.engine_mode === 'LEGACY_OSM_OSRM'
            ? 'border-emerald-600 bg-emerald-50/45 shadow-sm'
            : 'border-slate-200 bg-white hover:border-slate-300'"
          @click="form.engine_mode = 'LEGACY_OSM_OSRM'"
          @keydown.enter.prevent="form.engine_mode = 'LEGACY_OSM_OSRM'"
        >
          <div class="space-y-2.5">
            <div class="flex items-start justify-between gap-2">
              <div class="flex items-center gap-2">
                <input
                  type="radio"
                  name="engine_mode"
                  value="LEGACY_OSM_OSRM"
                  :checked="form.engine_mode === 'LEGACY_OSM_OSRM'"
                  class="w-4 h-4 accent-emerald-600"
                  @change="form.engine_mode = 'LEGACY_OSM_OSRM'"
                >
                <span class="font-extrabold text-[14.5px] text-[#0F172A]">
                  {{ bi(
                    'Option 1 — Giữ nguyên như hiện tại (OSM + OSRM / Valhalla)',
                    'Option 1 — 現行維持（OpenStreetMap + OSRM / Valhalla）',
                    'Option 1 — Current Default (OpenStreetMap + OSRM / Valhalla)'
                  ) }}
                </span>
              </div>
              <span class="badge ok shrink-0">0 VNĐ / {{ bi('tháng', '月', 'mo') }}</span>
            </div>

            <div class="rounded-lg bg-white/90 border border-slate-200 p-3 text-[12.5px] text-slate-700 space-y-1.5 leading-relaxed">
              <div class="font-bold text-slate-900">
                📍 {{ bi('Cơ chế lấy vị trí xe & tìm đường hiện tại:', '現在の車両位置取得とルート計算方式:', 'How vehicle position & routing currently work:') }}
              </div>
              <div>
                • <b>{{ bi('Vị trí xe thực tế:', '車両位置取得:', 'Live Vehicle GPS:') }}</b>
                {{ bi(
                  'Lấy từ chip GPS điện thoại trên App Tài xế khi Check-in ca sáng, bấm 3 bước tiến trình (Đang đón → Khách lên xe → Hoàn thành), hoặc đẩy trực tiếp qua API POST /api/v1/vehicles/{id}/gps (tự cảnh báo khi cách điểm đón ≤ 1.6 km).',
                  '運転手アプリの端末GPS（出勤チェックイン・3段階進行・POST /api/v1/vehicles/{id}/gps）から取得し、迎車1.6km以内で自動通知します。',
                  'Captured from Driver App hardware GPS during Check-in, 3-step trip transitions, and POST /api/v1/vehicles/{id}/gps (auto-alerts within 1.6 km of pickup).'
                ) }}
              </div>
              <div>
                • <b>{{ bi('Nội suy bám mặt đường:', '道路スナップ補間:', 'Road-Snapped Interpolation:') }}</b>
                {{ bi(
                  'Giữa các lần gửi GPS, vị trí xe trượt mượt đúng theo đường cong đường bộ thực tế (không vẽ đường chim bay).',
                  'GPS更新間隔中は実際の道路ポリラインに沿って滑らかに車両位置を補間表示します。',
                  'Between GPS pings, vehicle markers glide smoothly along actual road geometry rather than straight-line crow-flies.'
                ) }}
              </div>
              <div>
                • <b>{{ bi('Bản đồ & Lộ trình:', '地図と経路計算:', 'Map & Routing:') }}</b>
                {{ bi(
                  'Dùng OpenStreetMap + OSRM & Valhalla miễn phí 100% (gợi ý 2 tuyến đường bộ ô tô), nhưng chưa có dữ liệu kẹt xe / ngập úng thời gian thực.',
                  'OpenStreetMap + OSRM/Valhalla（完全無料・2ルート提案）を使用。リアルタイム渋滞・冠水データは含まれません。',
                  '100% free OpenStreetMap + OSRM/Valhalla dual car routes; does not include commercial live traffic jam or flood feeds.'
                ) }}
              </div>
            </div>
          </div>

          <div class="text-[11.8px] font-semibold text-emerald-800 flex items-center justify-between pt-1">
            <span>{{ bi('✔ Phù hợp chạy Demo, UAT hoặc tối ưu 0 đồng chi phí API', '✔ デモ・UAT・API費用ゼロ運用に最適', '✔ Ideal for Demo, UAT, or zero-API-cost operations') }}</span>
          </div>
        </div>

        <!-- OPTION 2: SMART HYBRID PA3 -->
        <div
          role="button"
          tabindex="0"
          data-testid="opt_map_mode_hybrid"
          class="rounded-xl border-2 p-4 transition-all cursor-pointer flex flex-col justify-between gap-3"
          :class="form.engine_mode === 'HYBRID_SMART_PA3'
            ? 'border-blue-600 bg-blue-50/45 shadow-sm'
            : 'border-slate-200 bg-white hover:border-slate-300'"
          @click="form.engine_mode = 'HYBRID_SMART_PA3'"
          @keydown.enter.prevent="form.engine_mode = 'HYBRID_SMART_PA3'"
        >
          <div class="space-y-2.5">
            <div class="flex items-start justify-between gap-2">
              <div class="flex items-center gap-2">
                <input
                  type="radio"
                  name="engine_mode"
                  value="HYBRID_SMART_PA3"
                  :checked="form.engine_mode === 'HYBRID_SMART_PA3'"
                  class="w-4 h-4 accent-blue-600"
                  @change="form.engine_mode = 'HYBRID_SMART_PA3'"
                >
                <span class="font-extrabold text-[14.5px] text-[#1E3A8A]">
                  {{ bi(
                    'Option 2 — Phương án 3: Hybrid Thông Minh (Vietmap + Google Routes + TomTom)',
                    'Option 2 — 方式3：スマートHybrid（Vietmap + Google Routes + TomTom）',
                    'Option 2 — Plan 3: Smart Hybrid (Vietmap + Google Routes + TomTom)'
                  ) }}
                </span>
              </div>
              <span class="badge info shrink-0">{{ bi('Khuyên dùng Production', '本番推奨', 'Recommended') }}</span>
            </div>

            <div class="rounded-lg bg-white/95 border border-blue-200 p-3 text-[12.5px] text-slate-700 space-y-1.5 leading-relaxed">
              <div class="font-bold text-[#1E3A8A]">
                🚀 {{ bi('Phối hợp tự động 3 nguồn API thương mại (Không cần lái xe báo tay):', '3つの商用APIを自動連携（運転手の手動報告不要）:', 'Automated 3-API orchestration (Zero manual driver reporting required):') }}
              </div>
              <div>
                • <b>Vietmap Platform API:</b>
                {{ bi(
                  'Hiển thị bản đồ nền, tìm địa chỉ KCN/tòa nhà Việt Nam & dẫn đường ô tô khung giờ thường (~42.5 đ/trans, chuẩn biển cấm ô tô theo giờ tại VN, có hóa đơn VAT).',
                  'ベトナム専用地図・住所検索・通常時間帯の自動車ルート（時間帯通行止め対応・VAT請求書発行可）。',
                  'Vietnam car map tiles, address autocomplete & off-peak car routing (~42.5 VND/trans, Vietnam car restriction aware, VAT invoice).'
                ) }}
              </div>
              <div>
                • <b>Google Routes API v2 (TRAFFIC_AWARE_OPTIMAL):</b>
                {{ bi(
                  'Tự động bật vào khung giờ cao điểm hoặc khi có sự cố/mưa ngập để phân đoạn Xanh / Vàng / Đỏ (TRAFFIC_ON_POLYLINE) và chọn tuyến né tắc chính xác từng phút.',
                  'ピーク時間帯や雨天・障害発生時に自動起動し、リアルタイム渋滞区間（緑/黄/赤）を解析して最適迂回ルートを算出します。',
                  'Auto-activates during rush hours or active hazards to compute TRAFFIC_ON_POLYLINE speed intervals and fastest jam-avoiding route.'
                ) }}
              </div>
              <div>
                • <b>TomTom Traffic Incidents API v5 (0 đ/tháng):</b>
                {{ bi(
                  'Tự động quét theo vùng 5 phút/lần trả về điểm Ngập úng (iconCategory=11), Đóng đường (8), Tai nạn (1) trong gói miễn phí 2.500 req/ngày.',
                  '5分毎にエリア自動スキャンし、冠水(11)・通行止め(8)・事故(1)を自動取得（無料枠2,500回/日内）。',
                  'Regional 5-min bbox scan returning automated Flooding (11), Road Closed (8) & Accident (1) alerts within the 2,500/day free tier.'
                ) }}
              </div>
            </div>
          </div>

          <div class="text-[11.8px] font-semibold text-blue-800 flex items-center justify-between pt-1">
            <span>{{ bi('✔ Tiết kiệm ~65–70% so với thuần Google Maps · Tự động Fallback an toàn nếu chưa nhập Key', '✔ 純Google比65〜70%コスト削減 · キー未設定時は自動でOSMへ安全フォールバック', '✔ Saves ~65–70% vs pure Google Maps · Auto safe-fallback when keys unset') }}</span>
          </div>
        </div>
      </div>
    </div>

    <!-- 3. Detailed Technical Parameters & API Keys -->
    <div class="card card-pad mb-4">
      <div class="font-extrabold text-[15px] text-[#0F172A] mb-3">
        {{ bi(
          '2. Thiết lập Nguồn GPS Xe, Khóa Bảo vệ Chi phí & Khóa Kết nối API',
          '2. 車両GPSソース・コスト保護ルール・APIキー設定',
          '2. Vehicle GPS Telemetry Source, Cost Guardrails & API Credentials'
        ) }}
      </div>

      <div class="grid grid-cols-1 md:grid-cols-3 gap-3.5 mb-3.5">
        <div class="field">
          <label>{{ bi('Nguồn lấy tọa độ GPS Xe', '車両GPS取得方式', 'Vehicle GPS Source') }}</label>
          <select v-model="form.gps_source_mode" class="input" data-testid="sel_gps_source_mode">
            <option value="APP_DEVICE_GPS">
              {{ bi('GPS App Tài xế + Nội suy tuyến (Hiện tại)', '運転手アプリGPS + 道路補間（現行）', 'Driver App GPS + Road Interpolation (Current)') }}
            </option>
            <option value="OBD_BLACKBOX_HYBRID">
              {{ bi('Hộp đen GPS Hợp chuẩn trên Xe + App dự phòng', '車載OBDブラックボックスGPS + アプリ併用', 'Vehicle OBD GPS Blackbox + App Backup') }}
            </option>
          </select>
        </div>

        <div class="field">
          <label>{{ bi('Nhà cung cấp Hộp đen GPS (nếu đấu nối)', '車載GPSプロバイダ', 'OBD / Blackbox Provider') }}</label>
          <select
            v-model="form.obd_provider"
            class="input"
            :disabled="form.gps_source_mode !== 'OBD_BLACKBOX_HYBRID'"
          >
            <option value="NONE">{{ bi('Chưa đấu nối hộp đen riêng', '未連携（アプリGPSのみ）', 'None (Driver App GPS Only)') }}</option>
            <option value="VIETMAP_MOTRAK">Vietmap Motrak / Vietmap GPS</option>
            <option value="BINH_ANH_BAGPS">Bình Anh (BA GPS Hợp chuẩn)</option>
            <option value="VIETTEL_VTRACKING">Viettel vTracking</option>
          </select>
        </div>

        <div class="field">
          <label>{{ bi('Khung giờ Cao điểm bật Google Routes Pro', 'Google渋滞最適化するピーク時間帯', 'Peak Windows for Google Routes Pro') }}</label>
          <input
            v-model="form.peak_hours_csv"
            type="text"
            class="input font-mono text-[12.5px]"
            placeholder="06:30-09:00,16:30-19:30"
          >
        </div>
      </div>

      <div class="grid grid-cols-1 sm:grid-cols-2 md:grid-cols-4 gap-3.5 mb-4">
        <div class="field">
          <label>{{ bi('Cache lưu tuyến đường (Phút)', 'ルートキャッシュ保持（分）', 'Route Cache TTL (Min)') }}</label>
          <input v-model.number="form.route_cache_ttl_minutes" type="number" min="1" max="60" class="input">
        </div>
        <div class="field">
          <label>{{ bi('Cửa sổ quét ETA trước giờ đón (Phút)', '迎車前ETAスキャン対象（分）', 'Morning Scan Window (Min)') }}</label>
          <input v-model.number="form.morning_scan_window_minutes" type="number" min="15" max="240" class="input">
        </div>
        <div class="field">
          <label>{{ bi('Khoảng cách xe di chuyển tối thiểu để gọi lại API (Mét)', '再計算する最小移動距離（m）', 'Min Move Distance to Re-query (m)') }}</label>
          <input v-model.number="form.morning_scan_min_move_meters" type="number" min="50" max="2000" class="input">
        </div>
        <div class="field">
          <label>{{ bi('Chu kỳ quét Ngập/Sự cố TomTom (Phút)', 'TomTom冠水スキャン周期（分）', 'TomTom Flood Scan Interval (Min)') }}</label>
          <input v-model.number="form.tomtom_flood_scan_interval_minutes" type="number" min="2" max="60" class="input">
        </div>
      </div>

      <div class="grid grid-cols-1 md:grid-cols-3 gap-3.5 mb-3">
        <div class="field">
          <label class="flex items-center justify-between">
            <span>Vietmap Platform API Key</span>
            <span class="text-[11px] font-bold" :class="hasVietmapKey ? 'text-emerald-700' : 'text-slate-400'">
              {{ hasVietmapKey ? bi('● Đã cấu hình', '● 設定済', '● Configured') : bi('○ Chưa nhập', '○ 未設定', '○ Unset') }}
            </span>
          </label>
          <input
            v-model="form.vietmap_api_key"
            type="password"
            class="input font-mono text-[12.5px]"
            data-testid="inp_vietmap_api_key"
            :placeholder="vietmapMasked || 'Nhập khóa từ maps.vietmap.vn...'"
          >
        </div>

        <div class="field">
          <label class="flex items-center justify-between">
            <span>Google Routes API v2 Key</span>
            <span class="text-[11px] font-bold" :class="hasGoogleKey ? 'text-emerald-700' : 'text-slate-400'">
              {{ hasGoogleKey ? bi('● Đã cấu hình', '● 設定済', '● Configured') : bi('○ Chưa nhập', '○ 未設定', '○ Unset') }}
            </span>
          </label>
          <input
            v-model="form.google_routes_api_key"
            type="password"
            class="input font-mono text-[12.5px]"
            data-testid="inp_google_routes_api_key"
            :placeholder="googleMasked || 'AIzaSy... (Compute Routes Pro)'"
          >
        </div>

        <div class="field">
          <label class="flex items-center justify-between">
            <span>TomTom Traffic Incidents Key</span>
            <span class="text-[11px] font-bold" :class="hasTomtomKey ? 'text-emerald-700' : 'text-slate-400'">
              {{ hasTomtomKey ? bi('● Đã cấu hình', '● 設定済', '● Configured') : bi('○ Chưa nhập (Free 2.500/ngày)', '○ 未設定（無料2,500/日）', '○ Unset (Free 2.5k/day)') }}
            </span>
          </label>
          <input
            v-model="form.tomtom_api_key"
            type="password"
            class="input font-mono text-[12.5px]"
            data-testid="inp_tomtom_api_key"
            :placeholder="tomtomMasked || 'developer.tomtom.com key...'"
          >
        </div>
      </div>

      <label class="inline-flex items-center gap-2 text-[12.5px] font-semibold text-slate-700 cursor-pointer select-none">
        <input v-model="form.auto_fallback_osm" type="checkbox" class="w-4 h-4 accent-blue-600">
        <span>{{ bi(
          'Tự động Fallback về OSRM / OpenStreetMap miễn phí khi chưa điền API Key hoặc khi nhà cung cấp hết hạn mức (Đảm bảo hệ thống hoạt động 24/7 không lỗi).',
          'APIキー未入力またはクォータ超過時は自動的に無料OSRM/OpenStreetMapへフォールバック（24時間無停止保証）。',
          'Automatically fall back to free OSRM/OpenStreetMap when API keys are blank or quota-limited (24/7 zero-downtime guarantee).'
        ) }}</span>
      </label>

      <!-- Live Probe Diagnostic Output -->
      <div
        v-if="probeResult"
        class="mt-3.5 rounded-xl border border-blue-200 bg-blue-50/60 p-3.5 text-[12.5px] space-y-1.5"
        data-testid="box_map_probe_result"
      >
        <div class="flex flex-wrap items-center justify-between gap-2">
          <div class="font-extrabold text-[#1E3A8A]">
            🧪 {{ bi('Kết quả Kiểm tra Tuyến Mẫu (Đào Tấn ➔ KCN Thăng Long):', 'テストルート評価結果（ダオタン ➔ タンロン工業団地）:', 'Sample Corridor Probe Result (Dao Tan ➔ Thang Long IP):') }}
            <span class="badge info ml-1.5">{{ probeResult.resolved_provider }}</span>
          </div>
          <span class="font-bold text-slate-700">
            {{ bi('Chi phí lượt gọi này:', 'このリクエストの費用:', 'Call Cost:') }}
            <b>{{ probeResult.estimated_call_cost_vnd }} VNĐ</b>
          </span>
        </div>
        <div class="text-slate-800">
          📏 <b>{{ probeResult.distance_km }} km</b> ·
          ⏱️ {{ bi('Giờ tiêu chuẩn:', '通常時間:', 'Base ETA:') }} <b>~{{ probeResult.static_duration_minutes }} {{ bi('phút', '分', 'min') }}</b> ·
          🚦 {{ bi('Giờ tính cả giao thông:', '渋滞考慮時間:', 'Traffic ETA:') }} <b>~{{ probeResult.traffic_duration_minutes }} {{ bi('phút', '分', 'min') }}</b>
          <span v-if="probeResult.congestion_delay_minutes > 0" class="text-rose-600 font-bold">
            (+{{ probeResult.congestion_delay_minutes }}p {{ bi('kẹt xe', '渋滞遅延', 'jam delay') }})
          </span>
        </div>
        <div class="text-slate-600">{{ probeResult.diagnostic_note }}</div>
      </div>
    </div>

    <!-- 4. Interactive Fleet Cost Estimator & Executive Comparison Matrix -->
    <div class="card card-pad">
      <div class="flex flex-wrap items-center justify-between gap-3 mb-3">
        <div>
          <div class="font-extrabold text-[15px] text-[#0F172A]">
            {{ bi(
              '3. Bảng Dự Toán & So Sánh Chi Phí Vận Hành Hàng Tháng Theo Quy Mô Đội Xe',
              '3. 車両台数別の月間マップ運用コスト比較シミュレーター',
              '3. Monthly Fleet Map Operating Cost Simulator & Executive Comparison'
            ) }}
          </div>
          <div class="text-[12.5px] text-slate-500">
            {{ bi(
              'Định mức chuẩn: 26 ngày/tháng · 3.5 chuyến/xe/ngày (~90 chuyến/tháng) · Đã bật Cache 5 phút & Khóa dịch chuyển 200m cho Cảnh báo sáng.',
              '基準：月26日稼働・1台あたり3.5便/日（約90便/月）・5分キャッシュおよび200m移動フィルタ適用済。',
              'Baseline: 26 active days/mo · 3.5 trips/vehicle/day (~90 trips/mo) · 5-min route cache & 200m movement guard enabled.'
            ) }}
          </div>
        </div>

        <div class="flex items-center gap-2.5 bg-slate-100 px-3 py-1.5 rounded-lg border border-slate-200">
          <span class="text-[12.5px] font-bold text-slate-700">{{ bi('Mô phỏng số xe:', '試算車両台数:', 'Simulate Fleet:') }}</span>
          <input
            v-model.number="simFleetSize"
            type="range"
            min="10"
            max="500"
            step="10"
            class="w-32 accent-blue-600"
          >
          <span class="font-extrabold text-[13.5px] text-[#1E3A8A] min-w-[64px] text-right">
            {{ simFleetSize }} {{ bi('xe', '台', 'cars') }}
          </span>
        </div>
      </div>

      <div class="table-wrap">
        <table class="table text-[12.5px]">
          <thead>
            <tr>
              <th>{{ bi('Quy mô Đội xe', '車両規模', 'Fleet Size') }}</th>
              <th>{{ bi('Option 1: Hiện tại (OSM / OSRM)', 'Option 1: 現行無料 OSM', 'Option 1: Current Free OSM') }}</th>
              <th>{{ bi('Thuần 100% Vietmap + TomTom', '100% Vietmap + TomTom', '100% Vietmap + TomTom') }}</th>
              <th class="!bg-blue-50 !text-[#1E3A8A]">
                {{ bi('Option 2: Hybrid Thông Minh (PA3 ★)', 'Option 2: スマートHybrid ★', 'Option 2: Smart Hybrid (PA3 ★)') }}
              </th>
              <th>{{ bi('Hybrid Full (100% Google Routes)', 'フルHybrid (全便Google)', 'Full Hybrid (100% Google)') }}</th>
              <th>{{ bi('Thuần 100% Google Maps', '100% Google Maps', '100% Google Maps') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="tier in fleetCostTiers"
              :key="tier.cars"
              :class="tier.cars === simFleetSize ? 'bg-blue-50/40 font-semibold' : ''"
            >
              <td class="font-bold text-[#0F172A]">
                {{ tier.cars }} {{ bi('Xe', '台', 'Cars') }}
                <div class="text-[11px] font-normal text-slate-500">~{{ (tier.cars * 90).toLocaleString('vi-VN') }} {{ bi('chuyến/tháng', '便/月', 'trips/mo') }}</div>
              </td>
              <td class="text-emerald-700 font-bold">0 VNĐ</td>
              <td>{{ formatVnd(calcPureVietmapCostVnd(tier.cars)) }}</td>
              <td class="bg-blue-50/55 font-extrabold text-[#1E3A8A]">
                {{ formatVnd(calcSmartHybridCostVnd(tier.cars)) }}
                <div class="text-[11px] font-semibold text-blue-700">
                  (~{{ formatVnd(Math.round(calcSmartHybridCostVnd(tier.cars) / tier.cars)) }}/{{ bi('xe', '台', 'car') }})
                </div>
              </td>
              <td>{{ formatVnd(calcFullHybridCostVnd(tier.cars)) }}</td>
              <td class="text-slate-500">{{ formatVnd(calcPureGoogleCostVnd(tier.cars)) }}</td>
            </tr>
          </tbody>
        </table>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { Activity, CloudRain, Coins, Compass, Loader2, Navigation, Save } from 'lucide-vue-next'
import { useNori } from '~/composables/useNori'
import { apiRequest } from '~/lib/noriApi'

interface MapEngineSettingsDto {
  engine_mode: 'LEGACY_OSM_OSRM' | 'HYBRID_SMART_PA3'
  gps_source_mode: 'APP_DEVICE_GPS' | 'OBD_BLACKBOX_HYBRID'
  obd_provider: string
  peak_hours_csv: string
  route_cache_ttl_minutes: number
  morning_scan_window_minutes: number
  morning_scan_min_move_meters: number
  tomtom_flood_scan_interval_minutes: number
  auto_fallback_osm: boolean
  has_vietmap_key: boolean
  has_google_routes_key: boolean
  has_tomtom_key: boolean
  vietmap_api_key_masked: string
  google_routes_api_key_masked: string
  tomtom_api_key_masked: string
  active_fleet_vehicle_count: number
  obd_linked_vehicle_count?: number
  is_peak_hour_now_vn: boolean
}

interface RouteProbeDto {
  active_engine_mode: string
  resolved_provider: string
  fallback_used: boolean
  is_peak_or_hazard_trigger: boolean
  distance_km: number
  static_duration_minutes: number
  traffic_duration_minutes: number
  congestion_delay_minutes: number
  traffic_level: string
  estimated_call_cost_vnd: number
  diagnostic_note: string
}

const { bi, toast } = useNori()

const loading = ref(false)
const saving = ref(false)
const testingRoute = ref(false)

const hasVietmapKey = ref(false)
const hasGoogleKey = ref(false)
const hasTomtomKey = ref(false)
const vietmapMasked = ref('')
const googleMasked = ref('')
const tomtomMasked = ref('')
const fleetVehicleCount = ref(30)
const obdLinkedVehicleCount = ref(0)
const simFleetSize = ref(30)
const isPeakNow = ref(false)
const probeResult = ref<RouteProbeDto | null>(null)

const form = reactive({
  engine_mode: 'LEGACY_OSM_OSRM' as 'LEGACY_OSM_OSRM' | 'HYBRID_SMART_PA3',
  gps_source_mode: 'APP_DEVICE_GPS' as 'APP_DEVICE_GPS' | 'OBD_BLACKBOX_HYBRID',
  obd_provider: 'NONE',
  peak_hours_csv: '06:30-09:00,16:30-19:30',
  route_cache_ttl_minutes: 5,
  morning_scan_window_minutes: 90,
  morning_scan_min_move_meters: 200,
  tomtom_flood_scan_interval_minutes: 5,
  auto_fallback_osm: true,
  vietmap_api_key: '',
  google_routes_api_key: '',
  tomtom_api_key: ''
})

const configuredKeysCount = computed(() =>
  (hasVietmapKey.value ? 1 : 0) + (hasGoogleKey.value ? 1 : 0) + (hasTomtomKey.value ? 1 : 0)
)

const fleetCostTiers = [
  { cars: 30 },
  { cars: 100 },
  { cars: 300 },
  { cars: 500 }
]

function vietmapUnitVnd(totalTrans: number): number {
  if (totalTrans <= 150000) return 42.5
  if (totalTrans <= 500000) return 35
  return 30
}

function googleRoutesCostVnd(requests: number): number {
  const billable = Math.max(0, requests - 5000)
  const tier1 = Math.min(billable, 95000)
  const tier2 = Math.max(0, billable - 95000)
  const usd = (tier1 / 1000) * 10 + (tier2 / 1000) * 8
  return Math.round(usd * 25500)
}

function calcPureVietmapCostVnd(cars: number): number {
  const trans = cars * 1500
  return Math.round(trans * vietmapUnitVnd(trans))
}

function calcSmartHybridCostVnd(cars: number): number {
  // 42% peak/rain routes via Google Routes Pro, 58% off-peak + tiles/autocomplete via Vietmap, TomTom free tier 0 VND
  const vmTrans = Math.round(cars * (770 + 720 * 0.58))
  const ggReqs = Math.round(cars * 720 * 0.42)
  return Math.round(vmTrans * vietmapUnitVnd(vmTrans)) + googleRoutesCostVnd(ggReqs)
}

function calcFullHybridCostVnd(cars: number): number {
  const vmTrans = cars * 770
  const ggReqs = cars * 720
  return Math.round(vmTrans * vietmapUnitVnd(vmTrans)) + googleRoutesCostVnd(ggReqs)
}

function calcPureGoogleCostVnd(cars: number): number {
  const routesVnd = googleRoutesCostVnd(cars * 720)
  const placesAndWebMapsUsd = Math.max(0, (cars * 250 - 10000) / 1000) * 4.5 + Math.max(0, (cars * 650 - 10000) / 1000) * 7.0
  return routesVnd + Math.round(placesAndWebMapsUsd * 25500)
}

function formatVnd(amount: number): string {
  return `${amount.toLocaleString('vi-VN')} đ`
}

function applyDto(dto: MapEngineSettingsDto): void {
  form.engine_mode = dto.engine_mode
  form.gps_source_mode = dto.gps_source_mode
  form.obd_provider = dto.obd_provider
  form.peak_hours_csv = dto.peak_hours_csv
  form.route_cache_ttl_minutes = dto.route_cache_ttl_minutes
  form.morning_scan_window_minutes = dto.morning_scan_window_minutes
  form.morning_scan_min_move_meters = dto.morning_scan_min_move_meters
  form.tomtom_flood_scan_interval_minutes = dto.tomtom_flood_scan_interval_minutes
  form.auto_fallback_osm = dto.auto_fallback_osm
  hasVietmapKey.value = dto.has_vietmap_key
  hasGoogleKey.value = dto.has_google_routes_key
  hasTomtomKey.value = dto.has_tomtom_key
  vietmapMasked.value = dto.vietmap_api_key_masked
  googleMasked.value = dto.google_routes_api_key_masked
  tomtomMasked.value = dto.tomtom_api_key_masked
  fleetVehicleCount.value = dto.active_fleet_vehicle_count
  obdLinkedVehicleCount.value = dto.obd_linked_vehicle_count || 0
  simFleetSize.value = Math.max(10, Math.min(500, Math.round(dto.active_fleet_vehicle_count / 10) * 10 || 30))
  isPeakNow.value = dto.is_peak_hour_now_vn
  form.vietmap_api_key = ''
  form.google_routes_api_key = ''
  form.tomtom_api_key = ''
}

async function loadSettings(): Promise<void> {
  loading.value = true
  try {
    const { envelope } = await apiRequest<MapEngineSettingsDto>('/map-engine/settings')
    if (envelope.ok && envelope.data) {
      applyDto(envelope.data)
    }
  } finally {
    loading.value = false
  }
}

async function saveConfig(): Promise<void> {
  if (saving.value) return
  saving.value = true
  try {
    const payload: Record<string, unknown> = {
      engine_mode: form.engine_mode,
      gps_source_mode: form.gps_source_mode,
      obd_provider: form.obd_provider,
      peak_hours_csv: form.peak_hours_csv,
      route_cache_ttl_minutes: form.route_cache_ttl_minutes,
      morning_scan_window_minutes: form.morning_scan_window_minutes,
      morning_scan_min_move_meters: form.morning_scan_min_move_meters,
      tomtom_flood_scan_interval_minutes: form.tomtom_flood_scan_interval_minutes,
      auto_fallback_osm: form.auto_fallback_osm
    }
    if (form.vietmap_api_key.trim()) payload.vietmap_api_key = form.vietmap_api_key.trim()
    if (form.google_routes_api_key.trim()) payload.google_routes_api_key = form.google_routes_api_key.trim()
    if (form.tomtom_api_key.trim()) payload.tomtom_api_key = form.tomtom_api_key.trim()

    const { envelope } = await apiRequest<MapEngineSettingsDto>('/map-engine/settings', {
      method: 'PUT',
      body: payload
    })
    if (envelope.ok && envelope.data) {
      applyDto(envelope.data)
      toast('MSG-COM-S01', 'Success')
    } else {
      toast('MSG-COM-E01', 'Error')
    }
  } finally {
    saving.value = false
  }
}

async function runLiveRouteProbe(forcePeak: boolean): Promise<void> {
  testingRoute.value = true
  try {
    const { envelope } = await apiRequest<RouteProbeDto>('/map-engine/test-route', {
      method: 'POST',
      body: { force_peak_or_rain: forcePeak }
    })
    if (envelope.ok && envelope.data) {
      probeResult.value = envelope.data
    }
  } finally {
    testingRoute.value = false
  }
}

onMounted(() => {
  loadSettings()
})
</script>
