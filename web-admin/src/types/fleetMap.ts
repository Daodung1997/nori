import type {
  HazardKind,
  RoadHazardZone
} from '~/lib/roadRoutingAndHazards'

export interface FleetActiveTripDto {
  booking_id: string
  booking_no: string
  passenger: string
  customer_name: string
  rental_type: string
  start_date: string
  end_date: string
  start_time: string
  end_time: string
  status: string
  trip_step: string
  is_overdue: boolean
  overdue_kind: string
  route_vi: string
  route_ja: string
  route_en: string
  maps_url: string
  gps_service_km: number
  pickup_lat: number
  pickup_lng: number
  dropoff_lat: number
  dropoff_lng: number
  route_polyline: Array<[number, number]>
}

export interface FleetVehicleMapItem {
  vehicle_id: string
  plate_no: string
  model_name: string
  seats: number
  min_license: string
  color_vi: string
  color_ja: string
  color_en: string
  branch: string
  branch_name_vi: string
  branch_name_ja: string
  branch_name_en: string
  current_odo_km: number
  idle_days: number
  fleet_state: string
  gps_source?: string
  gps_provider?: string
  gps_device_id?: string
  gps_linkage_status?: string
  last_gps_at?: string
  routing_profile?: string
  allow_toll_highway?: boolean
  lat: number
  lng: number
  speed_kmh: number
  location_vi: string
  location_ja: string
  location_en: string
  driver_id?: string | null
  driver_name?: string | null
  driver_phone?: string | null
  driver_license?: string | null
  driver_langs: string[]
  driver_on_leave: boolean
  maint_type?: string | null
  maint_to_date?: string | null
  maint_note?: string | null
  today_gps_km: number
  daily_limit_km: number
  today_trip_count: number
  active_booking?: FleetActiveTripDto | null
}

export interface FleetMapSummary {
  total_vehicles: number
  on_trip_count: number
  pickup_count: number
  waiting_count: number
  completed_today_count: number
  idle_count: number
  overdue_count: number
  need_sub_count: number
  monthly_off_count: number
  maintenance_count: number
}

export type MapTileStyle = 'osm' | 'bright' | 'satellite'
export type RouteDirectionMode = 'priority' | 'secondary'
export type FleetResolveAction = 'COMPLETE' | 'NO_SHOW_CANCEL' | 'EXTEND_DATE'

export interface FleetFilterChip {
  key: string
  dotCls: string
  label: string
  count: number
  activeCls: string
}

export interface FleetVisibleTile {
  key: string
  url: string
  left: number
  top: number
  z: number
  wx: number
  y: number
}

export interface SnappedVehiclePose {
  lat: number
  lng: number
  splitIndex: number
  bearingDeg: number
  progressRatio: number
  arrivedAtDest: boolean
}

export interface ProjectedVehicleMarker {
  veh: FleetVehicleMapItem
  x: number
  y: number
  rotationDeg: number
  isMoving: boolean
}

export interface ProjectedHazardPin {
  hazard: RoadHazardZone
  x: number
  y: number
}

export interface BackgroundRoadPolyline {
  id: string
  pointsAttr: string
  color: string
}

export interface ScreenChevron {
  x: number
  y: number
  angleDeg: number
}

export interface SelectedRoadSvgData {
  fullPointsAttr: string
  traveledPointsAttr: string
  aheadPointsAttr: string
  color: string
  dashed: boolean
}

export interface SelectedHazardSegmentSvg {
  kind: HazardKind
  pointsAttr: string
}

export interface SelectedEndpointsPx {
  pickup: { x: number, y: number }
  dropoff: { x: number, y: number }
}

export interface OnMapDirectionTagItem {
  x: number
  y: number
  km: number
  eta: number
}

export interface OnMapDirectionTags {
  priority: OnMapDirectionTagItem
  secondary: OnMapDirectionTagItem
}

export interface NewHazardDraftState {
  open: boolean
  lat: number
  lng: number
  kind: HazardKind
  road: string
  badge: string
  delayMin: number
  detail: string
}
