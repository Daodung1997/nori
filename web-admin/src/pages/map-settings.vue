<template>
  <main class="nr-page">
    <div class="page-head">
      <div>
        <h1 data-testid="lbl_map_settings_title">
          {{ bi(
            '🧭 Cấu hình Bản đồ, Vị trí Xe & Định tuyến Đường đi Ô tô',
            '🧭 地図・車両GPS・自動車ルート計算エンジン設定',
            '🧭 Map, Vehicle GPS & Car Routing Engine Settings'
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
        :class="form.engine_mode === 'LEGACY_OSM_OSRM' ? 'tone-emerald' : (form.engine_mode === 'PURE_VIETMAP' ? 'tone-slate' : 'tone-primary')"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Chế độ Định tuyến Đang chọn', '選択中ルートモード', 'Selected Routing Mode') }}</div>
          <span class="nr-stat-icon bg-blue-50 text-blue-600 border-blue-200/80">
            <Compass class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="text-[13.5px] font-extrabold text-[#0F172A] truncate" data-testid="kpi_map_active_mode">
            {{ activeModeTitle }}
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
              {{ bi(`Gắn IMEI từng xe (${obdLinkedVehicleCount}/${fleetVehicleCount}) →`, `車両別IMEI (${obdLinkedVehicleCount}/${fleetVehicleCount}) →`, `Per-Vehicle IMEI (${obdLinkedVehicleCount}/${fleetVehicleCount}) →`) }}
            </NuxtLink>
            <span class="nr-stat-pill bg-teal-50 text-teal-700 border-teal-200">
              {{ fleetVehicleCount }} {{ bi('xe', '台', 'cars') }}
            </span>
          </div>
        </div>
      </div>

      <div
        class="nr-stat-card"
        :class="requiredKeysReady ? 'tone-emerald' : 'tone-amber'"
      >
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">{{ bi('Trạng thái Khóa Kết nối API', 'APIキー設定状態', 'API Key Readiness') }}</div>
          <span class="nr-stat-icon bg-amber-50 text-amber-700 border-amber-200/80">
            <KeyRound class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="nr-stat-val-wrap">
            <span class="nr-stat-val text-[#0F172A]">{{ configuredKeysSummary }}</span>
          </div>
          <span class="nr-stat-pill bg-emerald-50 text-emerald-700 border-emerald-200">
            {{ form.auto_fallback_osm ? 'Safe Fallback ON' : 'Strict' }}
          </span>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row text-[11px] text-slate-600">
            <span>Vietmap: <b>{{ hasVietmapKey ? '✔' : '—' }}</b></span>
            <span>Google: <b>{{ hasGoogleKey ? '✔' : '—' }}</b></span>
          </div>
        </div>
      </div>

      <div class="nr-stat-card tone-primary">
        <div class="nr-stat-head">
          <div class="nr-stat-title truncate">
            {{ bi(`Chi phí ước tính (${simFleetSize} xe/tháng)`, `月間想定コスト (${simFleetSize}台)`, `Est. Cost (${simFleetSize} cars/mo)`) }}
          </div>
          <span class="nr-stat-icon bg-indigo-50 text-indigo-700 border-indigo-200/80">
            <Coins class="w-4 h-4" />
          </span>
        </div>
        <div class="nr-stat-main">
          <div class="text-[15px] font-extrabold text-[#1E3A8A]" data-testid="kpi_map_est_cost">
            {{ formatVnd(selectedModeEstimatedMonthlyVnd) }}
          </div>
        </div>
        <div class="nr-stat-foot">
          <div class="nr-stat-foot-row text-[11px] text-slate-500">
            <span>{{ bi('Thuần 100% Google:', '100% Google比:', 'vs 100% Google:') }} <b>{{ formatVnd(calcPureGoogleCostVnd(simFleetSize)) }}</b></span>
          </div>
        </div>
      </div>
    </div>

    <!-- 2. 3-Option Architecture Selector -->
    <div class="card card-pad mb-4">
      <div class="mb-3">
        <div class="font-extrabold text-[15.5px] text-[#0F172A]">
          {{ bi(
            '1. Chọn Phương án Vận hành Bản đồ & Định tuyến Đường đi Ô tô (3 Lựa chọn)',
            '1. 地図・車両位置および自動車ルート計算方式の選択（3つのオプション）',
            '1. Select Fleet Map & Car Routing Engine Mode (3 Options)'
          ) }}
        </div>
        <div class="text-[12.5px] text-slate-500">
          {{ bi(
            'Tùy chọn linh hoạt giữa Miễn phí (OSM + OSRM), Nội địa 100% có VAT (Vietmap) hoặc Kết hợp Google Maps tránh tắc khung giờ cao điểm.',
            '無料（OSM + OSRM）、ベトナム国内100%（Vietmap・VAT対応）、またはピーク時のみGoogle渋滞回避を組み合わせる方式から選択できます。',
            'Choose between Free (OSM + OSRM), 100% Vietnam Domestic with VAT (Vietmap), or Vietmap + Peak-Hour Google Traffic.'
          ) }}
        </div>
      </div>

      <div class="grid grid-cols-1 lg:grid-cols-3 gap-3.5">
        <!-- OPTION 1: OSM + OSRM -->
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
                <span class="font-extrabold text-[14px] text-[#0F172A]">
                  {{ bi('Option 1 — OSM + OSRM (Hiện tại)', 'Option 1 — OSM + OSRM（現行）', 'Option 1 — OSM + OSRM (Current)') }}
                </span>
              </div>
              <span class="badge ok shrink-0">0 VNĐ</span>
            </div>

            <div class="rounded-lg bg-white/95 border border-slate-200 p-3 text-[12px] text-slate-700 space-y-1.5 leading-relaxed">
              <div>
                • <b>{{ bi('Vị trí GPS xe:', '車両GPS:', 'Vehicle GPS:') }}</b>
                {{ bi(
                  'Từ chip GPS App Tài xế (Check-in, 3 bước chuyến, Live GPS ≤1.6km) + nội suy bám đường bộ thực tế.',
                  '運転手アプリ端末GPS（出勤・3段階進行・1.6km接近通知）＋道路ポリライン補間。',
                  'From Driver App hardware GPS + smooth road-snapped polyline interpolation.'
                ) }}
              </div>
              <div>
                • <b>{{ bi('Bản đồ & Lộ trình:', '地図とルート:', 'Map & Routing:') }}</b>
                {{ bi(
                  'OpenStreetMap + OSRM / Valhalla miễn phí 100% (gợi ý 2 tuyến đường bộ ô tô).',
                  'OpenStreetMap + OSRM / Valhalla 完全無料（2ルート提案）。',
                  '100% free OpenStreetMap + OSRM / Valhalla dual car routes.'
                ) }}
              </div>
              <div>
                • <b>{{ bi('Lưu ý:', '備考:', 'Note:') }}</b>
                {{ bi(
                  'Không cần API Key, không phát sinh phí; chưa có dữ liệu mật độ kẹt xe thời gian thực.',
                  'APIキー不要・費用ゼロ。リアルタイム渋滞情報は含まれません。',
                  'Zero API keys or fees; does not include live commercial traffic congestion.'
                ) }}
              </div>
            </div>
          </div>

          <div class="text-[11.5px] font-semibold text-emerald-800 pt-1">
            {{ bi('✔ Tối ưu 0 đồng chi phí bản đồ cho mọi số lượng xe', '✔ 台数無制限でマップ費用ゼロ運用', '✔ Zero monthly map cost for any fleet size') }}
          </div>
        </div>

        <!-- OPTION 2: 100% VIETMAP -->
        <div
          role="button"
          tabindex="0"
          data-testid="opt_map_mode_vietmap"
          class="rounded-xl border-2 p-4 transition-all cursor-pointer flex flex-col justify-between gap-3"
          :class="form.engine_mode === 'PURE_VIETMAP'
            ? 'border-teal-600 bg-teal-50/45 shadow-sm'
            : 'border-slate-200 bg-white hover:border-slate-300'"
          @click="form.engine_mode = 'PURE_VIETMAP'"
          @keydown.enter.prevent="form.engine_mode = 'PURE_VIETMAP'"
        >
          <div class="space-y-2.5">
            <div class="flex items-start justify-between gap-2">
              <div class="flex items-center gap-2">
                <input
                  type="radio"
                  name="engine_mode"
                  value="PURE_VIETMAP"
                  :checked="form.engine_mode === 'PURE_VIETMAP'"
                  class="w-4 h-4 accent-teal-600"
                  @change="form.engine_mode = 'PURE_VIETMAP'"
                >
                <span class="font-extrabold text-[14px] text-teal-950">
                  {{ bi('Option 2 — 100% Vietmap', 'Option 2 — 100% Vietmap', 'Option 2 — 100% Vietmap') }}
                </span>
              </div>
              <span class="badge teal shrink-0">{{ bi('100% Hóa đơn VAT', '国内VAT請求書', '100% VN VAT') }}</span>
            </div>

            <div class="rounded-lg bg-white/95 border border-teal-200 p-3 text-[12px] text-slate-700 space-y-1.5 leading-relaxed">
              <div>
                • <b>{{ bi('Bản đồ & Địa chỉ VN:', 'ベトナム地図・住所:', 'VN Map & Address:') }}</b>
                {{ bi(
                  'Hiển thị bản đồ hành chính VN, tìm chính xác cổng nhà máy, tòa nhà và khu công nghiệp.',
                  'ベトナム行政地図・工業団地ゲート・ビル名を正確に検索。',
                  'Accurate Vietnam industrial park gates, buildings & administrative addresses.'
                ) }}
              </div>
              <div>
                • <b>{{ bi('Định tuyến ô tô 24/7:', '24時間自動車ルート:', '24/7 Car Routing:') }}</b>
                {{ bi(
                  'Toàn bộ lộ trình tính qua Vietmap Car Routing (~30–42,5 đ/trans), tuân thủ biển cấm ô tô & tốc độ maxspeed tại VN.',
                  '全便Vietmap自動車ルートを使用（時間帯通行止め・制限速度対応）。',
                  'All trips routed via Vietmap Car Routing with Vietnam car restriction rules.'
                ) }}
              </div>
              <div>
                • <b>{{ bi('Quản lý & Kế toán:', '契約・経理:', 'Billing & Tax:') }}</b>
                {{ bi(
                  'Chỉ làm việc với 1 đầu mối Vietmap duy nhất, thanh toán VNĐ, xuất hóa đơn đỏ VAT, không mất thuế nhà thầu quốc tế.',
                  '契約窓口はVietmap1社のみ。VND決済・VAT赤インボイス100%対応。',
                  'Single domestic vendor, VND payment, full VAT invoice, zero foreign contractor tax.'
                ) }}
              </div>
            </div>
          </div>

          <div class="text-[11.5px] font-semibold text-teal-800 pt-1">
            {{ bi('✔ Rẻ hơn ~80% so với Google · Đơn giản 1 API Key duy nhất', '✔ Google比約80%安価・APIキー1つのみ', '✔ ~80% cheaper than Google · Single domestic API key') }}
          </div>
        </div>

        <!-- OPTION 3: VIETMAP + GOOGLE PEAK HOURS -->
        <div
          role="button"
          tabindex="0"
          data-testid="opt_map_mode_hybrid_peak"
          class="rounded-xl border-2 p-4 transition-all cursor-pointer flex flex-col justify-between gap-3"
          :class="form.engine_mode === 'HYBRID_VIETMAP_GOOGLE_PEAK'
            ? 'border-blue-600 bg-blue-50/45 shadow-sm'
            : 'border-slate-200 bg-white hover:border-slate-300'"
          @click="form.engine_mode = 'HYBRID_VIETMAP_GOOGLE_PEAK'"
          @keydown.enter.prevent="form.engine_mode = 'HYBRID_VIETMAP_GOOGLE_PEAK'"
        >
          <div class="space-y-2.5">
            <div class="flex items-start justify-between gap-2">
              <div class="flex items-center gap-2">
                <input
                  type="radio"
                  name="engine_mode"
                  value="HYBRID_VIETMAP_GOOGLE_PEAK"
                  :checked="form.engine_mode === 'HYBRID_VIETMAP_GOOGLE_PEAK'"
                  class="w-4 h-4 accent-blue-600"
                  @change="form.engine_mode = 'HYBRID_VIETMAP_GOOGLE_PEAK'"
                >
                <span class="font-extrabold text-[14px] text-[#1E3A8A]">
                  {{ bi('Option 3 — Vietmap + Google Giờ Cao Điểm', 'Option 3 — Vietmap + ピーク時Google', 'Option 3 — Vietmap + Peak-Hour Google') }}
                </span>
              </div>
              <span class="badge info shrink-0">{{ bi('Tối ưu Kẹt xe', '渋滞回避推奨', 'Smart Peak') }}</span>
            </div>

            <div class="rounded-lg bg-white/95 border border-blue-200 p-3 text-[12px] text-slate-700 space-y-1.5 leading-relaxed">
              <div>
                • <b>{{ bi('Giờ thường & Bản đồ nền:', '通常時間・地図表示:', 'Off-Peak & Base Map:') }}</b>
                {{ bi(
                  'Dùng Vietmap cho 100% hiển thị bản đồ, tìm kiếm địa chỉ VN và dẫn đường ngoài giờ cao điểm.',
                  '地図表示・住所検索・オフピーク経路はすべて低コストなVietmapを使用。',
                  'Uses low-cost Vietmap for all map tiles, VN address search & off-peak routing.'
                ) }}
              </div>
              <div>
                • <b>{{ bi('Giờ cao điểm (06:30–09:00, 16:30–19:30):', 'ピーク時間帯（朝夕ラッシュ）:', 'Rush Hours (06:30–09:00, 16:30–19:30):') }}</b>
                {{ bi(
                  'Tự động bật Google Maps Traffic tiêu chuẩn (TRAFFIC_AWARE $5/1k — KHÔNG dùng Routes Pro đắt tiền), miễn phí 10.000 lượt/tháng đầu.',
                  '標準Google Traffic（$5/1k・高価なRoutes Pro不使用・月1万回無料）を自動起動し渋滞遅延と迂回路を算出。',
                  'Auto-switches to standard Google Traffic ($5/1k, 10k free/mo — no costly Routes Pro) to avoid jams.'
                ) }}
              </div>
              <div>
                • <b>{{ bi('Bảo vệ chi phí:', 'コスト保護:', 'Cost Guardrails:') }}</b>
                {{ bi(
                  'Cache lộ trình 5 phút + Khóa di chuyển 200m giúp đội 30 xe gần như nằm trọn trong gói miễn phí 10k lượt Google.',
                  '5分キャッシュ＋200m移動フィルタにより30台規模ならGoogle無料枠内で稼働可能。',
                  '5-min cache + 200m move filter keeps ~30-car fleets inside Google’s 10k free tier.'
                ) }}
              </div>
            </div>
          </div>

          <div class="text-[11.5px] font-semibold text-blue-800 pt-1">
            {{ bi('✔ Tiết kiệm ~75% so với thuần Google mà vẫn né tắc giờ cao điểm', '✔ 純Google比約75%削減しつつラッシュ渋滞を回避', '✔ Saves ~75% vs pure Google with full rush-hour jam avoidance') }}
          </div>
        </div>
      </div>
    </div>

    <!-- 3. Detailed Technical Parameters & API Keys -->
    <div class="card card-pad mb-4">
      <div class="font-extrabold text-[15px] text-[#0F172A] mb-3">
        {{ bi(
          '2. Thiết lập Nguồn GPS Xe, Khung Giờ Cao Điểm & Khóa Kết Nối API',
          '2. 車両GPSソース・ピーク時間帯・APIキー設定',
          '2. Vehicle GPS Source, Peak-Hour Windows & API Credentials'
        ) }}
      </div>

      <div class="grid grid-cols-1 md:grid-cols-3 gap-3.5 mb-3.5">
        <div class="field">
          <label>{{ bi('Nguồn lấy tọa độ GPS Xe mặc định', '標準の車両GPS取得方式', 'Default Vehicle GPS Source') }}</label>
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
          <label>{{ bi('Hãng Hộp đen GPS mặc định (Gắn IMEI ở mục Quản lý Xe)', '標準の車載GPSプロバイダ', 'Default OBD GPS Vendor') }}</label>
          <select
            v-model="form.obd_provider"
            class="input"
            :disabled="form.gps_source_mode !== 'OBD_BLACKBOX_HYBRID'"
          >
            <option value="NONE">{{ bi('Theo cấu hình riêng trên từng xe', '車両ごとの個別設定に従う', 'Follow per-vehicle setting') }}</option>
            <option value="VIETMAP_MOTRAK">Vietmap Motrak / Vietmap GPS</option>
            <option value="BINH_ANH_BAGPS">Bình Anh (BA GPS Hợp chuẩn)</option>
            <option value="VIETTEL_VTRACKING">Viettel vTracking</option>
          </select>
        </div>

        <div class="field">
          <label>{{ bi('Khung giờ Cao điểm bật Google Traffic (Áp dụng Option 3)', 'Google渋滞計算を起動するピーク時間帯（Option 3用）', 'Peak Windows for Google Traffic (Option 3)') }}</label>
          <input
            v-model="form.peak_hours_csv"
            type="text"
            class="input font-mono text-[12.5px]"
            :disabled="form.engine_mode !== 'HYBRID_VIETMAP_GOOGLE_PEAK'"
            placeholder="06:30-09:00,16:30-19:30"
          >
        </div>
      </div>

      <div class="grid grid-cols-1 sm:grid-cols-3 gap-3.5 mb-4">
        <div class="field">
          <label>{{ bi('Cache lưu tuyến đường trùng (Phút)', '同一ルートキャッシュ保持（分）', 'Route Cache TTL (Min)') }}</label>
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
      </div>

      <div class="grid grid-cols-1 md:grid-cols-2 gap-3.5 mb-3">
        <div class="field">
          <label class="flex items-center justify-between">
            <span>Vietmap Platform API Key {{ bi('(Dùng cho Option 2 & Option 3)', '（Option 2・3で使用）', '(Used by Option 2 & 3)') }}</span>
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
            <span>Google Maps Traffic API Key {{ bi('(Tiêu chuẩn TRAFFIC_AWARE — Chỉ dùng cho Option 3)', '（標準TRAFFIC_AWARE・Option 3のみ）', '(Standard TRAFFIC_AWARE — Option 3 Only)') }}</span>
            <span class="text-[11px] font-bold" :class="hasGoogleKey ? 'text-emerald-700' : 'text-slate-400'">
              {{ hasGoogleKey ? bi('● Đã cấu hình', '● 設定済', '● Configured') : bi('○ Chưa nhập (10.000 req/tháng Free)', '○ 未設定（月10,000回無料）', '○ Unset (10k/mo Free)') }}
            </span>
          </label>
          <input
            v-model="form.google_maps_api_key"
            type="password"
            class="input font-mono text-[12.5px]"
            data-testid="inp_google_maps_api_key"
            :disabled="form.engine_mode === 'PURE_VIETMAP'"
            :placeholder="googleMasked || 'AIzaSy... (Google Standard Traffic Routing)'"
          >
        </div>
      </div>

      <div class="space-y-2">
        <label class="inline-flex items-center gap-2 text-[12.5px] font-semibold text-slate-700 cursor-pointer select-none">
          <input v-model="form.auto_fallback_osm" type="checkbox" class="w-4 h-4 accent-blue-600">
          <span>{{ bi(
            'Tự động Fallback về OSM + OSRM miễn phí khi chưa điền API Key hoặc khi hết hạn mức (Đảm bảo hệ thống hoạt động 24/7 không gián đoạn).',
            'APIキー未入力またはクォータ超過時は自動的に無料OSM + OSRMへフォールバック（24時間無停止保証）。',
            'Automatically fall back to free OSM + OSRM when API keys are blank or quota-limited (24/7 zero-downtime guarantee).'
          ) }}</span>
        </label>

        <label
          v-if="form.engine_mode === 'HYBRID_VIETMAP_GOOGLE_PEAK'"
          class="flex items-center gap-2 text-[12.5px] font-semibold text-indigo-800 bg-indigo-50/70 border border-indigo-200 rounded-lg px-3 py-2 cursor-pointer select-none"
        >
          <input
            v-model="form.demo_peak_traffic_simulation"
            type="checkbox"
            class="w-4 h-4 accent-indigo-600"
            data-testid="chk_demo_peak_sim"
          >
          <span>🧪 {{ bi(
            'Chế độ Demo Khách hàng: Mô phỏng trực quan Kẹt xe Giờ cao điểm (+phút trễ & đường Polyline màu Đỏ/Cam trên Web + 2 App) ngay cả khi chưa nhập Google API Key.',
            '顧客デモモード：Google APIキー未入力時でもピーク渋滞遅延（＋分・赤/橙ルート線）をWebと両アプリで視覚シミュレーション表示します。',
            'Customer Demo Mode: Visually simulate rush-hour traffic jam delays (+min & Red/Amber polylines on Web & Mobile Apps) when Google API Key is unset.'
          ) }}</span>
        </label>
      </div>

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
            {{ bi('Đơn giá lượt gọi này:', 'このリクエストの単価:', 'Call Cost:') }}
            <b>{{ probeResult.estimated_call_cost_vnd }} VNĐ</b>
          </span>
        </div>
        <div class="text-slate-800">
          📏 <b>{{ probeResult.distance_km }} km</b> ·
          ⏱️ {{ bi('Giờ tiêu chuẩn:', '通常時間:', 'Base ETA:') }} <b>~{{ probeResult.static_duration_minutes }} {{ bi('phút', '分', 'min') }}</b> ·
          🚦 {{ bi('Giờ thực tế:', '渋滞考慮時間:', 'Traffic ETA:') }} <b>~{{ probeResult.traffic_duration_minutes }} {{ bi('phút', '分', 'min') }}</b>
          <span v-if="probeResult.congestion_delay_minutes > 0" class="text-rose-600 font-bold">
            (+{{ probeResult.congestion_delay_minutes }}p {{ bi('kẹt xe', '渋滞遅延', 'jam delay') }})
          </span>
        </div>
        <div class="text-slate-600">{{ probeResult.diagnostic_note }}</div>
      </div>
    </div>

    <!-- 4. Interactive Fleet Cost Estimator & 3-Option Comparison Matrix -->
    <div class="card card-pad">
      <div class="flex flex-wrap items-center justify-between gap-3 mb-3">
        <div>
          <div class="font-extrabold text-[15px] text-[#0F172A]">
            {{ bi(
              '3. Bảng Dự Toán & So Sánh Chi Phí Hàng Tháng Giữa 3 Phương Án (30 – 500 Xe)',
              '3. 車両台数別・3方式の月間マップ運用コスト比較表（30〜500台）',
              '3. Monthly Fleet Map Cost Comparison Across the 3 Options (30 – 500 Vehicles)'
            ) }}
          </div>
          <div class="text-[12.5px] text-slate-500">
            {{ bi(
              'Định mức thực tế: 26 ngày/tháng · ~90 chuyến/xe/tháng · Đã bật Cache 5 phút & Khóa dịch chuyển 200m (Google tính gói chuẩn TRAFFIC_AWARE $5/1k, miễn phí 10.000 lượt đầu/tháng).',
              '基準：月26日稼働・約90便/台/月・5分キャッシュ＋200m移動フィルタ適用（Googleは標準TRAFFIC_AWARE $5/1k、月1万回無料枠適用）。',
              'Baseline: 26 days/mo · ~90 trips/car/mo · 5-min cache & 200m filter (Google Standard TRAFFIC_AWARE $5/1k with 10,000 free calls/mo).'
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
              <th>{{ bi('Option 1: OSM + OSRM (Hiện tại)', 'Option 1: OSM + OSRM（無料）', 'Option 1: OSM + OSRM (Free)') }}</th>
              <th class="!bg-teal-50 !text-teal-900">
                {{ bi('Option 2: 100% Vietmap (100% VAT)', 'Option 2: 100% Vietmap（VAT対応）', 'Option 2: 100% Vietmap (VAT)') }}
              </th>
              <th class="!bg-blue-50 !text-[#1E3A8A]">
                {{ bi('Option 3: Vietmap + Google Giờ Cao Điểm ★', 'Option 3: Vietmap + ピーク時Google ★', 'Option 3: Vietmap + Peak Google ★') }}
              </th>
              <th>{{ bi('Tham chiếu: Thuần 100% Google Maps', '参考: 100% Google Maps', 'Reference: 100% Google Maps') }}</th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="tier in fleetCostTiers"
              :key="tier.cars"
              :class="tier.cars === simFleetSize ? 'bg-blue-50/35 font-semibold' : ''"
            >
              <td class="font-bold text-[#0F172A]">
                {{ tier.cars }} {{ bi('Xe', '台', 'Cars') }}
                <div class="text-[11px] font-normal text-slate-500">~{{ (tier.cars * 90).toLocaleString('vi-VN') }} {{ bi('chuyến/tháng', '便/月', 'trips/mo') }}</div>
              </td>
              <td class="text-emerald-700 font-bold">0 VNĐ</td>
              <td class="bg-teal-50/45 font-extrabold text-teal-900">
                {{ formatVnd(calcPureVietmapCostVnd(tier.cars)) }}
                <div class="text-[11px] font-semibold text-teal-700">
                  (~{{ formatVnd(Math.round(calcPureVietmapCostVnd(tier.cars) / tier.cars)) }}/{{ bi('xe', '台', 'car') }})
                </div>
              </td>
              <td class="bg-blue-50/55 font-extrabold text-[#1E3A8A]">
                {{ formatVnd(calcVietmapGooglePeakCostVnd(tier.cars)) }}
                <div class="text-[11px] font-semibold text-blue-700">
                  (~{{ formatVnd(Math.round(calcVietmapGooglePeakCostVnd(tier.cars) / tier.cars)) }}/{{ bi('xe', '台', 'car') }})
                </div>
              </td>
              <td class="text-slate-500">
                {{ formatVnd(calcPureGoogleCostVnd(tier.cars)) }}
                <div class="text-[11px] text-slate-400">
                  (~{{ formatVnd(Math.round(calcPureGoogleCostVnd(tier.cars) / tier.cars)) }}/{{ bi('xe', '台', 'car') }})
                </div>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
    </div>
  </main>
</template>

<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { Activity, Coins, Compass, KeyRound, Loader2, Navigation, Save } from 'lucide-vue-next'
import { ensureMapEngineClientConfigLoaded } from '~/composables/useMapEngineClient'
import { useNori } from '~/composables/useNori'
import { apiRequest } from '~/lib/noriApi'
import { clearClientRoadRouteCaches } from '~/lib/roadRoutingAndHazards'

type MapEngineMode = 'LEGACY_OSM_OSRM' | 'PURE_VIETMAP' | 'HYBRID_VIETMAP_GOOGLE_PEAK'

interface MapEngineSettingsDto {
  engine_mode: MapEngineMode
  gps_source_mode: 'APP_DEVICE_GPS' | 'OBD_BLACKBOX_HYBRID'
  obd_provider: string
  peak_hours_csv: string
  route_cache_ttl_minutes: number
  morning_scan_window_minutes: number
  morning_scan_min_move_meters: number
  auto_fallback_osm: boolean
  demo_peak_traffic_simulation?: boolean
  has_vietmap_key: boolean
  has_google_maps_key: boolean
  vietmap_api_key_masked: string
  google_maps_api_key_masked: string
  active_fleet_vehicle_count: number
  obd_linked_vehicle_count?: number
  is_peak_hour_now_vn: boolean
}

interface RouteProbeDto {
  active_engine_mode: string
  resolved_provider: string
  fallback_used: boolean
  is_peak_trigger: boolean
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
const vietmapMasked = ref('')
const googleMasked = ref('')
const fleetVehicleCount = ref(30)
const obdLinkedVehicleCount = ref(0)
const simFleetSize = ref(30)
const isPeakNow = ref(false)
const probeResult = ref<RouteProbeDto | null>(null)

const form = reactive({
  engine_mode: 'LEGACY_OSM_OSRM' as MapEngineMode,
  gps_source_mode: 'APP_DEVICE_GPS' as 'APP_DEVICE_GPS' | 'OBD_BLACKBOX_HYBRID',
  obd_provider: 'NONE',
  peak_hours_csv: '06:30-09:00,16:30-19:30',
  route_cache_ttl_minutes: 5,
  morning_scan_window_minutes: 90,
  morning_scan_min_move_meters: 200,
  auto_fallback_osm: true,
  demo_peak_traffic_simulation: false,
  vietmap_api_key: '',
  google_maps_api_key: ''
})

const activeModeTitle = computed(() => {
  if (form.engine_mode === 'PURE_VIETMAP') {
    return bi('🗺️ Option 2 · 100% Vietmap', '🗺️ Option 2 · 100% Vietmap', '🗺️ Option 2 · 100% Vietmap')
  }
  if (form.engine_mode === 'HYBRID_VIETMAP_GOOGLE_PEAK') {
    return bi('🚦 Option 3 · Vietmap + Google Cao điểm', '🚦 Option 3 · Vietmap + ピーク時Google', '🚦 Option 3 · Vietmap + Peak Google')
  }
  return bi('🟢 Option 1 · OSM + OSRM (0đ)', '🟢 Option 1 · OSM + OSRM（無料）', '🟢 Option 1 · OSM + OSRM (Free)')
})

const requiredKeysReady = computed(() => {
  if (form.engine_mode === 'LEGACY_OSM_OSRM') return true
  if (form.engine_mode === 'PURE_VIETMAP') return hasVietmapKey.value
  return hasVietmapKey.value && hasGoogleKey.value
})

const configuredKeysSummary = computed(() => {
  if (form.engine_mode === 'LEGACY_OSM_OSRM') return bi('0 Key cần nhập', 'キー不要', '0 Keys Needed')
  if (form.engine_mode === 'PURE_VIETMAP') return `${hasVietmapKey.value ? 1 : 0}/1 API Key`
  const cnt = (hasVietmapKey.value ? 1 : 0) + (hasGoogleKey.value ? 1 : 0)
  return `${cnt}/2 API Key`
})

const selectedModeEstimatedMonthlyVnd = computed(() => {
  if (form.engine_mode === 'LEGACY_OSM_OSRM') return 0
  if (form.engine_mode === 'PURE_VIETMAP') return calcPureVietmapCostVnd(simFleetSize.value)
  return calcVietmapGooglePeakCostVnd(simFleetSize.value)
})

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

/**
 * Standard Google Maps Traffic-Aware Routing ($5.00/1k for 0-100k, $4.00/1k for 100k-500k,
 * first 10,000 calls/month free, +12.5% FX & Foreign Contractor Tax allowance in Vietnam).
 */
function googleStandardTrafficCostVnd(requests: number): number {
  const billable = Math.max(0, requests - 10000)
  const tier1 = Math.min(billable, 90000)
  const tier2 = Math.max(0, billable - 90000)
  const usd = (tier1 / 1000) * 5.0 + (tier2 / 1000) * 4.0
  return Math.round(usd * 25500 * 1.125)
}

function calcPureVietmapCostVnd(cars: number): number {
  const trans = cars * 1500
  return Math.round(trans * vietmapUnitVnd(trans))
}

function calcVietmapGooglePeakCostVnd(cars: number): number {
  // ~38% routes fall inside rush-hour windows (routed via Google Standard Traffic),
  // ~62% off-peak routes + 100% map tiles & VN address autocomplete handled by Vietmap.
  const vmTrans = Math.round(cars * (770 + 720 * 0.62))
  const ggPeakReqs = Math.round(cars * 720 * 0.38)
  return Math.round(vmTrans * vietmapUnitVnd(vmTrans)) + googleStandardTrafficCostVnd(ggPeakReqs)
}

function calcPureGoogleCostVnd(cars: number): number {
  const routesVnd = googleStandardTrafficCostVnd(cars * 720)
  const placesAndWebMapsUsd = Math.max(0, (cars * 250 - 10000) / 1000) * 4.5 + Math.max(0, (cars * 650 - 10000) / 1000) * 7.0
  return routesVnd + Math.round(placesAndWebMapsUsd * 25500 * 1.125)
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
  form.auto_fallback_osm = dto.auto_fallback_osm
  form.demo_peak_traffic_simulation = Boolean(dto.demo_peak_traffic_simulation)
  hasVietmapKey.value = dto.has_vietmap_key
  hasGoogleKey.value = dto.has_google_maps_key
  vietmapMasked.value = dto.vietmap_api_key_masked
  googleMasked.value = dto.google_maps_api_key_masked
  fleetVehicleCount.value = dto.active_fleet_vehicle_count
  obdLinkedVehicleCount.value = dto.obd_linked_vehicle_count || 0
  simFleetSize.value = Math.max(10, Math.min(500, Math.round(dto.active_fleet_vehicle_count / 10) * 10 || 30))
  isPeakNow.value = dto.is_peak_hour_now_vn
  form.vietmap_api_key = ''
  form.google_maps_api_key = ''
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
      auto_fallback_osm: form.auto_fallback_osm,
      demo_peak_traffic_simulation: form.demo_peak_traffic_simulation
    }
    if (form.vietmap_api_key.trim()) payload.vietmap_api_key = form.vietmap_api_key.trim()
    if (form.google_maps_api_key.trim()) payload.google_maps_api_key = form.google_maps_api_key.trim()

    const { status, envelope } = await apiRequest<MapEngineSettingsDto>('/map-engine/settings', {
      method: 'PUT',
      body: payload
    })
    if (status === 200 && envelope.ok && envelope.data) {
      applyDto(envelope.data)
      clearClientRoadRouteCaches()
      await ensureMapEngineClientConfigLoaded(true)
      toast('MSG-COM-S01', 'Success')
    } else {
      toast(envelope.code || 'MSG-COM-E01', 'Error')
    }
  } finally {
    saving.value = false
  }
}

async function runLiveRouteProbe(forcePeak: boolean): Promise<void> {
  if (testingRoute.value) return
  testingRoute.value = true
  try {
    const { status, envelope } = await apiRequest<RouteProbeDto>('/map-engine/test-route', {
      method: 'POST',
      body: {
        origin_lat: 21.0342,
        origin_lng: 105.8112,
        dest_lat: 21.1186,
        dest_lng: 105.7812,
        force_peak_hour: forcePeak ? true : undefined
      }
    })
    if (status === 200 && envelope.ok && envelope.data) {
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
