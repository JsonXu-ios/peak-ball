<script setup lang="ts">
import { computed, onMounted, ref } from 'vue'
import { Bar } from 'vue-chartjs'
import {
  BarElement,
  CategoryScale,
  Chart as ChartJS,
  Legend,
  LinearScale,
  LineController,
  LineElement,
  PointElement,
  Tooltip,
  type ActiveElement,
  type ChartEvent,
  type TooltipItem,
} from 'chart.js'
import { getFakeDay, getFakeStatistics, getFakeTeam } from '@/api'

ChartJS.register(BarElement, CategoryScale, LinearScale, LineController, LineElement, PointElement, Tooltip, Legend)

interface Group {
  key: string
  count: number
  fake: number
  expected: number
  excess: number
  z: number
  upsets: number
  draws: number
  expected_upsets: number
}

interface DayBand {
  date: string
  band: string
  count: number
  upsets: number
  draws: number
  expected: number
  variance: number
}

/** 一天（或一组天）合并后的假球数。 */
interface Slice {
  key: string
  count: number
  upsets: number
  draws: number
  expected: number
  variance: number
}

interface Team {
  id: number
  name: string
  league: string
  all: Group
  last10: Group
  last20: Group
  recent: number[]
}

interface Match {
  match_id: string
  date: string
  match_time: string
  league: string
  home: string
  guest: string
  home_id: number
  guest_id: number
  home_score: number
  guest_score: number
  odds: number[]
  prob: number[]
  result: number
  favorite: number
  fake: number
  expected: number
  jingcai: boolean
}

interface Report {
  generated_at: string
  start_date: string
  end_date: string
  finished: number
  total: Group
  jingcai: Group
  days: Group[]
  days_beyond: number
  day_bands: DayBand[]
  band_order: string[]
  leagues: Group[]
  bands: Group[]
  teams: Team[]
  memory: { label: string; count: number; before: number; next: number; z: number }[]
  memory_note: string
}

interface Detail {
  summary: Group
  last10?: Group
  last20?: Group
  matches: Match[]
}

const HOT = '#C0392B' // 假球比赔率预期多
const COLD = '#1E8E5A' // 假球比赔率预期少
const FLAT = '#A9B4C2' // 在随机波动之内
const OUTCOMES = ['主胜', '平', '客胜']

const loading = ref(false)
const error = ref('')
const report = ref<Report | null>(null)

const dayDetail = ref<Detail | null>(null)
const dayKey = ref('')
const teamDetail = ref<Detail | null>(null)
const team = ref<Team | null>(null)
const opponent = ref<number | null>(null)
const teamSide = ref<'high' | 'low'>('high')
const teamSearch = ref('')

const pct = (v: number, digits = 1) => `${(v * 100).toFixed(digits)}%`
const signed = (v: number, digits = 1) => `${v > 0 ? '+' : ''}${(v * 100).toFixed(digits)}`
const zColor = (z: number) => (z >= 2 ? HOT : z <= -2 ? COLD : FLAT)
const zText = (z: number) => `${z > 0 ? '+' : ''}${z.toFixed(2)}`
function zClass(z: number) {
  return z >= 2 ? 'text-error font-weight-bold' : z <= -2 ? 'text-success font-weight-bold' : ''
}

async function load(refresh: boolean) {
  loading.value = true
  error.value = ''
  try {
    const { data } = await getFakeStatistics(refresh ? { refresh: 1 } : undefined)
    report.value = data as Report
  } catch (requestError) {
    const err = requestError as { response?: { data?: { error?: string } }; message?: string }
    error.value = err.response?.data?.error || err.message || '加载失败'
  } finally {
    loading.value = false
  }
}

async function openDay(day: string) {
  dayKey.value = day
  const { data } = await getFakeDay({ date: day })
  dayDetail.value = data as Detail
}

async function openTeam(row: Team) {
  team.value = row
  opponent.value = null
  const { data } = await getFakeTeam({ team: row.id })
  teamDetail.value = data as Detail
}

// ---------- 按日期：假球率的波动 ----------
/** 低赔档筛选：0 = 全部，其余 = 只看低赔方赔率在前 N 档以内的比赛。 */
const bandLimit = ref(0)
const minCount = ref(10)
const bandChoices = [
  { title: '全部比赛', value: 0 },
  { title: '低赔方低于 2.10', value: 4 },
  { title: '低赔方低于 1.80', value: 3 },
  { title: '低赔方低于 1.50', value: 2 },
  { title: '低赔方低于 1.30', value: 1 },
]
const WEEKDAYS = ['周一', '周二', '周三', '周四', '周五', '周六', '周日']

function emptySlice(key: string): Slice {
  return { key, count: 0, upsets: 0, draws: 0, expected: 0, variance: 0 }
}
function addTo(target: Slice, row: { count: number; upsets: number; draws: number; expected: number; variance: number }) {
  target.count += row.count
  target.upsets += row.upsets
  target.draws += row.draws
  target.expected += row.expected
  target.variance += row.variance
}
const rate = (s: Slice) => (s.count ? s.upsets / s.count : 0)
const sliceZ = (s: Slice) => (s.variance > 0 ? (s.upsets - s.expected) / Math.sqrt(s.variance) : 0)

/** 按所选赔率档合并出的每一天（不筛场次）。 */
const allDays = computed<Slice[]>(() => {
  const data = report.value
  if (!data) return []
  const allowed = bandLimit.value ? new Set(data.band_order.slice(0, bandLimit.value)) : null
  const byDate = new Map<string, Slice>()
  for (const row of data.day_bands) {
    if (allowed && !allowed.has(row.band)) continue
    let slice = byDate.get(row.date)
    if (!slice) byDate.set(row.date, (slice = emptySlice(row.date)))
    addTo(slice, row)
  }
  return [...byDate.values()]
})
/** 图上和波动统计用的天：场次太少的天假球率跳得厉害，按最少场次筛掉。 */
const days = computed(() => allDays.value.filter((d) => d.count >= minCount.value))

function merge(key: string, list: Slice[]) {
  const total = emptySlice(key)
  list.forEach((d) => addTo(total, d))
  return total
}

const dayStats = computed(() => {
  const list = days.value
  if (list.length < 2) return null
  const rates = list.map(rate)
  const mean = rates.reduce((a, b) => a + b, 0) / rates.length
  const sd = Math.sqrt(rates.reduce((a, b) => a + (b - mean) ** 2, 0) / (rates.length - 1))
  // 纯随机时每天假球率该有的标准差：场次越少越大。
  const randomSd = Math.sqrt(list.reduce((a, d) => a + d.variance / d.count ** 2, 0) / list.length)
  const zs = list.map(sliceZ)
  const sumSquares = zs.reduce((a, z) => a + z * z, 0)
  let lag = 0
  for (let i = 1; i < zs.length; i++) lag += zs[i] * zs[i - 1]
  const sorted = [...list].sort((a, b) => rate(b) - rate(a))
  return {
    total: merge('合计', list),
    mean,
    sd,
    randomSd,
    beyond: zs.filter((z) => Math.abs(z) >= 2).length,
    more: zs.filter((z) => z >= 2).length,
    fewer: zs.filter((z) => z <= -2).length,
    lag: sumSquares > 0 ? lag / sumSquares : 0,
    highest: sorted.slice(0, 5),
    lowest: sorted.slice(-5).reverse(),
  }
})

const weekdayRows = computed(() => {
  const groups = WEEKDAYS.map((name) => emptySlice(name))
  for (const d of allDays.value) addTo(groups[(new Date(`${d.key}T00:00:00Z`).getUTCDay() + 6) % 7], d)
  return groups.filter((g) => g.count > 0)
})
const monthRows = computed(() => {
  const groups = new Map<string, Slice>()
  for (const d of allDays.value) {
    const key = d.key.slice(0, 7)
    let slice = groups.get(key)
    if (!slice) groups.set(key, (slice = emptySlice(key)))
    addTo(slice, d)
  }
  return [...groups.values()]
})

/** 以每天为中心、前后各 3 个比赛日的假球率（按场次加权）。 */
const smooth = computed(() =>
  days.value.map((_, i) => {
    const window = days.value.slice(Math.max(0, i - 3), i + 4)
    return +(rate(merge('', window)) * 100).toFixed(1)
  }),
)

const dayChart = computed(
  () =>
    ({
      labels: days.value.map((d) => d.key.slice(5)),
      datasets: [
        {
          type: 'line',
          label: '前后 7 个比赛日平均',
          data: smooth.value,
          borderColor: '#1F2D3D',
          borderWidth: 2,
          pointRadius: 0,
          tension: 0.3,
        },
        {
          type: 'line',
          label: '赔率预期',
          data: days.value.map((d) => +((d.expected / d.count) * 100).toFixed(1)),
          borderColor: '#8A97A8',
          borderWidth: 1.5,
          borderDash: [5, 4],
          pointRadius: 0,
        },
        {
          label: '平局',
          data: days.value.map((d) => +((d.draws / d.count) * 100).toFixed(1)),
          backgroundColor: '#E0A33A',
          stack: 'fake',
        },
        {
          label: '另一边赢',
          data: days.value.map((d) => +(((d.upsets - d.draws) / d.count) * 100).toFixed(1)),
          backgroundColor: '#C0392B',
          stack: 'fake',
        },
      ],
      // eslint-disable-next-line @typescript-eslint/no-explicit-any
    }) as any,
)

const dayOptions = computed(() => ({
  responsive: true,
  maintainAspectRatio: false,
  interaction: { mode: 'index' as const, intersect: false },
  plugins: {
    legend: { position: 'bottom' as const },
    tooltip: {
      callbacks: {
        title: (items: TooltipItem<'bar'>[]) => {
          const d = days.value[items[0].dataIndex]
          return d ? `${d.key}  ${d.count} 场，假球 ${d.upsets} 场（${pct(rate(d))}），z ${zText(sliceZ(d))}` : ''
        },
      },
    },
  },
  scales: {
    y: { stacked: true, beginAtZero: true, title: { display: true, text: '假球率（%）' } },
    x: { stacked: true, ticks: { maxRotation: 0, autoSkip: true, maxTicksLimit: 20 } },
  },
  onClick: (_event: ChartEvent, elements: ActiveElement[]) => {
    if (elements.length) openDay(days.value[elements[0].index].key)
  },
}))

function groupTooltip(groups: Group[]) {
  return (item: TooltipItem<'bar'>) => {
    const g = groups[item.dataIndex]
    return [
      `${g.count} 场，z ${zText(g.z)}`,
      `假球 ${g.upsets} 场（${pct(g.upsets / g.count)}），其中平局 ${g.draws} 场`,
      `赔率预期 ${g.expected_upsets} 场（${pct(g.expected_upsets / g.count)}）`,
    ]
  }
}

// ---------- 按联赛 ----------
const leagues = computed(() => report.value?.leagues ?? [])
const leagueBeyond = computed(() => leagues.value.filter((l) => Math.abs(l.z) >= 2).length)
const leagueChart = computed(() => ({
  labels: leagues.value.map((l) => `${l.key}（${l.count}）`),
  datasets: [
    {
      label: 'z',
      data: leagues.value.map((l) => l.z),
      backgroundColor: leagues.value.map((l) => zColor(l.z)),
    },
  ],
}))
const leagueOptions = computed(() => ({
  indexAxis: 'y' as const,
  responsive: true,
  maintainAspectRatio: false,
  plugins: { legend: { display: false }, tooltip: { callbacks: { label: groupTooltip(leagues.value) } } },
  scales: {
    x: { title: { display: true, text: 'z（正 = 假球比赔率预期多）' }, suggestedMin: -3.5, suggestedMax: 3.5 },
    y: { ticks: { autoSkip: false, font: { size: 11 } } },
  },
}))

// ---------- 按赔率档 ----------
const bands = computed(() => report.value?.bands ?? [])
const bandChart = computed(() => ({
  labels: bands.value.map((b) => `${b.key}（${b.count}）`),
  datasets: [
    {
      label: '假球率：实际',
      data: bands.value.map((b) => +((b.upsets / b.count) * 100).toFixed(1)),
      backgroundColor: '#3B6FB6',
    },
    {
      label: '假球率：赔率预期',
      data: bands.value.map((b) => +((b.expected_upsets / b.count) * 100).toFixed(1)),
      backgroundColor: '#C9D3E0',
    },
  ],
}))
const bandOptions = {
  responsive: true,
  maintainAspectRatio: false,
  plugins: { legend: { position: 'bottom' as const } },
  scales: {
    y: { title: { display: true, text: '假球率（%）' }, beginAtZero: true },
    x: { title: { display: true, text: '低赔方的平均欧赔（场次）' } },
  },
}

// ---------- 按球队 ----------
const teams = computed(() => report.value?.teams ?? [])
const teamBeyond = computed(() => teams.value.filter((t) => Math.abs(t.last10.z) >= 2).length)
const teamRows = computed(() => {
  const keyword = teamSearch.value.trim()
  if (keyword) return teams.value.filter((t) => t.name.includes(keyword) || t.league.includes(keyword)).slice(0, 60)
  const sorted = teamSide.value === 'high' ? teams.value : [...teams.value].reverse()
  return sorted.slice(0, 40)
})

/** 近 20 场的小柱图：每根柱子一场，向上（红）= 假球，向下（绿）= 低赔方打出。 */
function spark(values: number[]) {
  const width = 6
  return values.map((v, i) => {
    const h = 14
    return { x: i * width, y: v >= 0 ? 20 - h : 20, h: Math.max(h, 1), fill: v >= 0 ? HOT : COLD }
  })
}

const opponents = computed(() => {
  if (!team.value || !teamDetail.value) return []
  const seen = new Map<number, { id: number; name: string; count: number }>()
  for (const m of teamDetail.value.matches) {
    const home = m.home_id === team.value.id
    const id = home ? m.guest_id : m.home_id
    const item = seen.get(id) ?? { id, name: home ? m.guest : m.home, count: 0 }
    item.count++
    seen.set(id, item)
  }
  return [...seen.values()]
    .filter((o) => o.count >= 2)
    .map((o) => ({ title: `${o.name}（${o.count} 场）`, value: o.id }))
})

const teamMatches = computed(() => {
  const list = teamDetail.value?.matches ?? []
  if (!opponent.value) return list
  return list.filter((m) => m.home_id === opponent.value || m.guest_id === opponent.value)
})

const teamChart = computed(() => ({
  labels: teamMatches.value.map((m) => m.date.slice(5)),
  datasets: [
    {
      label: '假球（100 = 假，0 = 低赔方打出）',
      data: teamMatches.value.map((m) => +(m.fake * 100).toFixed(1)),
      backgroundColor: teamMatches.value.map((m) => (m.fake > m.expected ? HOT : COLD)),
    },
    {
      label: '赔率预期的假球概率',
      data: teamMatches.value.map((m) => +(m.expected * 100).toFixed(1)),
      backgroundColor: '#C9D3E0',
    },
  ],
}))
const teamOptions = computed(() => ({
  responsive: true,
  maintainAspectRatio: false,
  plugins: {
    legend: { position: 'bottom' as const },
    tooltip: {
      callbacks: {
        title: (items: TooltipItem<'bar'>[]) => {
          const m = teamMatches.value[items[0].dataIndex]
          return m ? `${m.date} ${m.home} ${m.home_score}:${m.guest_score} ${m.guest}` : ''
        },
      },
    },
  },
  scales: { y: { title: { display: true, text: '%' }, beginAtZero: true, max: 100 } },
}))

onMounted(() => load(false))
</script>

<template>
  <div>
    <div class="d-flex flex-wrap align-center mb-4 ga-3">
      <div>
        <h2 class="text-h5 font-weight-bold">
          <v-icon color="error" class="mr-1">mdi-drama-masks</v-icon>假球分布
        </h2>
        <div class="text-body-2 text-medium-emphasis mt-1">
          假球 = 低赔方没有打出。平局算假球，另一边赢了也算假球。低赔方 = 平均欧赔里赔率最低的一方。
          <strong>z</strong> 是假球比赔率预期多了多少，|z| ≥ 2 才算超出随机波动。
        </div>
      </div>
      <v-spacer />
      <span v-if="report" class="text-caption text-medium-emphasis">统计时间：{{ report.generated_at }}</span>
      <v-btn :loading="loading" color="primary" variant="tonal" prepend-icon="mdi-refresh" @click="load(true)">重新统计</v-btn>
    </div>

    <v-alert v-if="error" type="error" variant="tonal" class="mb-5">{{ error }}</v-alert>
    <v-progress-linear v-if="loading && !report" indeterminate class="mb-5" />

    <template v-if="report">
      <v-row class="mb-1">
        <v-col cols="12" md="3">
          <v-card variant="tonal" color="info">
            <v-card-text>
              <div class="text-body-2">可计算场次</div>
              <div class="text-h4 font-weight-bold mt-1">{{ report.total.count.toLocaleString() }}</div>
              <div class="text-caption mt-1">
                完赛 {{ report.finished.toLocaleString() }} 场，其余缺平均欧赔 · {{ report.start_date }} 至 {{ report.end_date }}
              </div>
            </v-card-text>
          </v-card>
        </v-col>
        <v-col cols="12" md="3">
          <v-card variant="tonal">
            <v-card-text>
              <div class="text-body-2 text-medium-emphasis">全部比赛：假球率</div>
              <div class="text-h4 font-weight-bold mt-1">{{ pct(report.total.upsets / report.total.count) }}</div>
              <div class="text-caption mt-1">
                假球 {{ report.total.upsets.toLocaleString() }} 场，赔率预期 {{ report.total.expected_upsets.toLocaleString() }} 场，z
                <span :class="zClass(report.total.z)">{{ zText(report.total.z) }}</span>
              </div>
            </v-card-text>
          </v-card>
        </v-col>
        <v-col cols="12" md="3">
          <v-card variant="tonal">
            <v-card-text>
              <div class="text-body-2 text-medium-emphasis">假球里：平局 / 另一边赢</div>
              <div class="text-h4 font-weight-bold mt-1">
                {{ report.total.draws.toLocaleString() }} / {{ (report.total.upsets - report.total.draws).toLocaleString() }}
              </div>
              <div class="text-caption mt-1">
                平局占全部比赛 {{ pct(report.total.draws / report.total.count) }}，另一边赢占
                {{ pct((report.total.upsets - report.total.draws) / report.total.count) }}
              </div>
            </v-card-text>
          </v-card>
        </v-col>
        <v-col cols="12" md="3">
          <v-card variant="tonal">
            <v-card-text>
              <div class="text-body-2 text-medium-emphasis">竞彩比赛：假球率</div>
              <div class="text-h4 font-weight-bold mt-1">{{ pct(report.jingcai.upsets / report.jingcai.count) }}</div>
              <div class="text-caption mt-1">
                {{ report.jingcai.count }} 场，假球 {{ report.jingcai.upsets }} 场，赔率预期 {{ report.jingcai.expected_upsets }} 场，z
                <span :class="zClass(report.jingcai.z)">{{ zText(report.jingcai.z) }}</span>
              </div>
            </v-card-text>
          </v-card>
        </v-col>
      </v-row>

      <v-card class="mb-5">
        <v-card-title class="text-subtitle-1 font-weight-bold">假球率的波动（按日期）</v-card-title>
        <v-card-subtitle class="text-wrap">
          每根柱子是一天的假球率：黄色是平局，红色是另一边赢。虚线是赔率预期，黑线是前后 7 个比赛日的平均。点柱子看当天比赛。
        </v-card-subtitle>
        <v-card-text>
          <div class="d-flex flex-wrap align-center ga-3 mb-3">
            <v-select v-model="bandLimit" :items="bandChoices" label="比赛范围" density="compact" hide-details style="max-width: 220px" />
            <v-text-field
              v-model.number="minCount" type="number" min="1" label="每天至少多少场才画" density="compact" hide-details
              style="max-width: 200px"
            />
            <span class="text-caption text-medium-emphasis">
              共 {{ allDays.length }} 个比赛日，画出 {{ days.length }} 个
            </span>
          </div>
          <div style="height: 340px"><Bar :data="dayChart" :options="dayOptions" /></div>

          <v-row v-if="dayStats" class="mt-3">
            <v-col cols="12" md="4">
              <div class="text-subtitle-2 font-weight-bold mb-1">波动有多大</div>
              <v-table density="compact">
                <tbody>
                  <tr><td>场次 / 假球</td><td class="text-right">{{ dayStats.total.count.toLocaleString() }} / {{ dayStats.total.upsets.toLocaleString() }}</td></tr>
                  <tr><td>假球率（合计）</td><td class="text-right font-weight-bold">{{ pct(rate(dayStats.total)) }}</td></tr>
                  <tr><td>赔率预期</td><td class="text-right">{{ pct(dayStats.total.expected / dayStats.total.count) }}</td></tr>
                  <tr><td>每天假球率的平均</td><td class="text-right">{{ pct(dayStats.mean) }}</td></tr>
                  <tr><td>每天假球率的标准差</td><td class="text-right font-weight-bold">{{ pct(dayStats.sd) }}</td></tr>
                  <tr><td>纯随机时该有的标准差</td><td class="text-right">{{ pct(dayStats.randomSd) }}</td></tr>
                  <tr>
                    <td>超出随机范围的天数</td>
                    <td class="text-right">{{ dayStats.beyond }}（多 {{ dayStats.more }}，少 {{ dayStats.fewer }}）/ {{ days.length }}</td>
                  </tr>
                  <tr><td>纯随机时大约</td><td class="text-right">{{ (days.length * 0.046).toFixed(0) }} 天</td></tr>
                  <tr><td>前一天和后一天的相关</td><td class="text-right">{{ dayStats.lag.toFixed(2) }}</td></tr>
                </tbody>
              </v-table>
              <div class="text-caption text-medium-emphasis mt-1">
                相关接近 0 = 今天假球多不多，和昨天没关系；接近 1 = 假球多的日子连着来。
              </div>
            </v-col>
            <v-col cols="12" md="4">
              <div class="text-subtitle-2 font-weight-bold mb-1">假球最多 / 最少的 5 天</div>
              <v-table density="compact">
                <thead><tr><th>日期</th><th class="text-right">场次</th><th class="text-right">假球率</th><th class="text-right">预期</th><th class="text-right">z</th></tr></thead>
                <tbody>
                  <tr v-for="d in dayStats.highest" :key="`h${d.key}`" style="cursor: pointer" @click="openDay(d.key)">
                    <td>{{ d.key }}</td><td class="text-right">{{ d.count }}</td>
                    <td class="text-right text-error">{{ pct(rate(d)) }}</td>
                    <td class="text-right">{{ pct(d.expected / d.count) }}</td>
                    <td class="text-right" :class="zClass(sliceZ(d))">{{ zText(sliceZ(d)) }}</td>
                  </tr>
                  <tr><td colspan="5" class="text-center text-medium-emphasis">···</td></tr>
                  <tr v-for="d in dayStats.lowest" :key="`l${d.key}`" style="cursor: pointer" @click="openDay(d.key)">
                    <td>{{ d.key }}</td><td class="text-right">{{ d.count }}</td>
                    <td class="text-right text-success">{{ pct(rate(d)) }}</td>
                    <td class="text-right">{{ pct(d.expected / d.count) }}</td>
                    <td class="text-right" :class="zClass(sliceZ(d))">{{ zText(sliceZ(d)) }}</td>
                  </tr>
                </tbody>
              </v-table>
            </v-col>
            <v-col cols="12" md="4">
              <div class="text-subtitle-2 font-weight-bold mb-1">按星期 / 按月</div>
              <v-table density="compact">
                <thead><tr><th></th><th class="text-right">场次</th><th class="text-right">假球率</th><th class="text-right">预期</th><th class="text-right">z</th></tr></thead>
                <tbody>
                  <tr v-for="g in weekdayRows" :key="g.key">
                    <td>{{ g.key }}</td><td class="text-right">{{ g.count }}</td>
                    <td class="text-right">{{ pct(rate(g)) }}</td>
                    <td class="text-right">{{ pct(g.expected / g.count) }}</td>
                    <td class="text-right" :class="zClass(sliceZ(g))">{{ zText(sliceZ(g)) }}</td>
                  </tr>
                  <tr><td colspan="5" class="text-center text-medium-emphasis">···</td></tr>
                  <tr v-for="g in monthRows" :key="g.key">
                    <td>{{ g.key }}</td><td class="text-right">{{ g.count }}</td>
                    <td class="text-right">{{ pct(rate(g)) }}</td>
                    <td class="text-right">{{ pct(g.expected / g.count) }}</td>
                    <td class="text-right" :class="zClass(sliceZ(g))">{{ zText(sliceZ(g)) }}</td>
                  </tr>
                </tbody>
              </v-table>
              <div class="text-caption text-medium-emphasis mt-1">星期和月份不受「每天至少多少场」影响。</div>
            </v-col>
          </v-row>
        </v-card-text>
        <template v-if="dayDetail">
          <v-divider />
          <v-card-text>
            <div class="d-flex align-center mb-2">
              <div class="text-subtitle-2 font-weight-bold">
                {{ dayKey }}（全部比赛）：{{ dayDetail.summary.count }} 场，假球 {{ dayDetail.summary.upsets }} 场（其中平局
                {{ dayDetail.summary.draws }} 场），赔率预期 {{ dayDetail.summary.expected_upsets }} 场，z {{ zText(dayDetail.summary.z) }}
              </div>
              <v-spacer />
              <v-btn size="small" variant="text" @click="dayDetail = null">收起</v-btn>
            </div>
            <v-table density="compact" fixed-header height="320">
              <thead>
                <tr><th>时间</th><th>联赛</th><th>比赛</th><th>比分</th><th>平均欧赔</th><th>赛果</th><th class="text-right">假球</th><th class="text-right">预期概率</th></tr>
              </thead>
              <tbody>
                <tr v-for="m in dayDetail.matches" :key="m.match_id">
                  <td>{{ m.match_time.slice(11) }}</td>
                  <td>{{ m.league }}<v-chip v-if="m.jingcai" size="x-small" class="ml-1" color="primary" variant="tonal">竞彩</v-chip></td>
                  <td>{{ m.home }} vs {{ m.guest }}</td>
                  <td>{{ m.home_score }}:{{ m.guest_score }}</td>
                  <td>{{ m.odds.map((o) => o.toFixed(2)).join(' / ') }}</td>
                  <td>{{ OUTCOMES[m.result] }}</td>
                  <td class="text-right" :class="m.fake ? 'text-error font-weight-bold' : 'text-success'">{{ m.fake ? '假' : '—' }}</td>
                  <td class="text-right text-medium-emphasis">{{ pct(m.expected) }}</td>
                </tr>
              </tbody>
            </v-table>
          </v-card-text>
        </template>
      </v-card>

      <v-row>
        <v-col cols="12" md="6">
          <v-card class="mb-5">
            <v-card-title class="text-subtitle-1 font-weight-bold">按赔率档</v-card-title>
            <v-card-subtitle>蓝柱低于灰柱 = 这一档的假球比赔率说的少。</v-card-subtitle>
            <v-card-text>
              <div style="height: 300px"><Bar :data="bandChart" :options="bandOptions" /></div>
              <v-table density="compact" class="mt-2">
                <thead><tr><th>低赔方欧赔</th><th class="text-right">场次</th><th class="text-right">假球</th><th class="text-right">其中平局</th><th class="text-right">预期</th><th class="text-right">z</th></tr></thead>
                <tbody>
                  <tr v-for="b in bands" :key="b.key">
                    <td>{{ b.key }}</td>
                    <td class="text-right">{{ b.count }}</td>
                    <td class="text-right">{{ b.upsets }}（{{ pct(b.upsets / b.count) }}）</td>
                    <td class="text-right">{{ b.draws }}</td>
                    <td class="text-right">{{ b.expected_upsets }}</td>
                    <td class="text-right" :class="zClass(b.z)">{{ zText(b.z) }}</td>
                  </tr>
                </tbody>
              </v-table>
            </v-card-text>
          </v-card>

          <v-card class="mb-5">
            <v-card-title class="text-subtitle-1 font-weight-bold">球队有没有记忆</v-card-title>
            <v-card-subtitle class="text-wrap">{{ report.memory_note }}</v-card-subtitle>
            <v-card-text>
              <v-table density="compact">
                <thead><tr><th>之前 10 场</th><th class="text-right">样本</th><th class="text-right">之前每场多出的假球</th><th class="text-right">下一场多出的假球</th><th class="text-right">z</th></tr></thead>
                <tbody>
                  <tr v-for="row in report.memory" :key="row.label">
                    <td>{{ row.label }}</td>
                    <td class="text-right">{{ row.count }}</td>
                    <td class="text-right">{{ signed(row.before) }}</td>
                    <td class="text-right">{{ signed(row.next) }}</td>
                    <td class="text-right" :class="zClass(row.z)">{{ zText(row.z) }}</td>
                  </tr>
                </tbody>
              </v-table>
              <div class="text-caption text-medium-emphasis mt-2">单位是百分点：+5 = 假球率比赔率预期高 5 个点。</div>
            </v-card-text>
          </v-card>
        </v-col>

        <v-col cols="12" md="6">
          <v-card class="mb-5">
            <v-card-title class="text-subtitle-1 font-weight-bold">按联赛</v-card-title>
            <v-card-subtitle>
              {{ leagues.length }} 个联赛（至少 40 场）里有 {{ leagueBeyond }} 个 |z| ≥ 2；纯随机时大约 {{ (leagues.length * 0.046).toFixed(0) }} 个。
            </v-card-subtitle>
            <v-card-text>
              <div :style="{ height: `${Math.max(240, leagues.length * 18)}px` }">
                <Bar :data="leagueChart" :options="leagueOptions" />
              </div>
            </v-card-text>
          </v-card>
        </v-col>
      </v-row>

      <v-card class="mb-5">
        <v-card-title class="text-subtitle-1 font-weight-bold">按球队</v-card-title>
        <v-card-subtitle>
          {{ teams.length }} 支球队（至少 8 场）里，近 10 场 |z| ≥ 2 的有 {{ teamBeyond }} 支；纯随机时大约
          {{ (teams.length * 0.046).toFixed(0) }} 支。点球队看逐场和交锋。
        </v-card-subtitle>
        <v-card-text>
          <div class="d-flex flex-wrap align-center ga-3 mb-3">
            <v-btn-toggle v-model="teamSide" mandatory density="compact" color="primary">
              <v-btn value="high">近 10 场假球最多</v-btn>
              <v-btn value="low">近 10 场假球最少</v-btn>
            </v-btn-toggle>
            <v-text-field v-model="teamSearch" label="搜球队或联赛" density="compact" hide-details clearable style="max-width: 260px" />
          </div>
          <v-table density="compact" fixed-header height="420">
            <thead>
              <tr>
                <th>球队</th><th>联赛</th><th class="text-right">场次</th>
                <th class="text-right">近 10 场假球 / 预期</th><th class="text-right">近 10 z</th>
                <th class="text-right">近 20 z</th><th class="text-right">全部 z</th><th>近 20 场（旧 → 新）</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="row in teamRows" :key="row.id" style="cursor: pointer" :class="{ 'bg-grey-lighten-4': team?.id === row.id }" @click="openTeam(row)">
                <td class="font-weight-medium">{{ row.name }}</td>
                <td>{{ row.league }}</td>
                <td class="text-right">{{ row.all.count }}</td>
                <td class="text-right">{{ row.last10.upsets }} / {{ row.last10.expected_upsets }}</td>
                <td class="text-right" :class="zClass(row.last10.z)">{{ zText(row.last10.z) }}</td>
                <td class="text-right" :class="zClass(row.last20.z)">{{ zText(row.last20.z) }}</td>
                <td class="text-right" :class="zClass(row.all.z)">{{ zText(row.all.z) }}</td>
                <td>
                  <svg width="120" height="40">
                    <line x1="0" y1="20" x2="120" y2="20" stroke="#D5DCE6" />
                    <rect v-for="(bar, i) in spark(row.recent)" :key="i" :x="bar.x" :y="bar.y" width="5" :height="bar.h" :fill="bar.fill" />
                  </svg>
                </td>
              </tr>
            </tbody>
          </v-table>
        </v-card-text>

        <template v-if="team && teamDetail">
          <v-divider />
          <v-card-text>
            <div class="d-flex flex-wrap align-center ga-3 mb-3">
              <div class="text-subtitle-2 font-weight-bold">
                {{ team.name }}：{{ teamMatches.length }} 场
                <template v-if="!opponent && teamDetail.last10">
                  · 近 10 场 z {{ zText(teamDetail.last10.z) }} · 近 20 场 z {{ zText(teamDetail.last20?.z ?? 0) }} · 全部 z {{ zText(teamDetail.summary.z) }}
                </template>
              </div>
              <v-spacer />
              <v-select
                v-model="opponent" :items="opponents" label="只看交锋" density="compact" hide-details clearable
                style="max-width: 260px" :no-data-text="'库里没有交手两场以上的对手'"
              />
              <v-btn size="small" variant="text" @click="team = null">收起</v-btn>
            </div>
            <div style="height: 260px"><Bar :data="teamChart" :options="teamOptions" /></div>
            <v-table density="compact" class="mt-3" fixed-header height="300">
              <thead>
                <tr><th>日期</th><th>联赛</th><th>比赛</th><th>比分</th><th>平均欧赔</th><th>赛果</th><th class="text-right">假球</th><th class="text-right">预期概率</th></tr>
              </thead>
              <tbody>
                <tr v-for="m in [...teamMatches].reverse()" :key="m.match_id">
                  <td>{{ m.date }}</td>
                  <td>{{ m.league }}</td>
                  <td>{{ m.home }} vs {{ m.guest }}</td>
                  <td>{{ m.home_score }}:{{ m.guest_score }}</td>
                  <td>{{ m.odds.map((o) => o.toFixed(2)).join(' / ') }}</td>
                  <td>{{ OUTCOMES[m.result] }}</td>
                  <td class="text-right" :class="m.fake ? 'text-error font-weight-bold' : 'text-success'">{{ m.fake ? '假' : '—' }}</td>
                  <td class="text-right text-medium-emphasis">{{ pct(m.expected) }}</td>
                </tr>
              </tbody>
            </v-table>
          </v-card-text>
        </template>
      </v-card>

      <v-alert type="info" variant="tonal" density="compact">
        低赔方本来就不会每场都打出：1.5 的赔率自己就承认有三成多不打出，所以要和虚线（赔率预期）比着看。
        缺平均欧赔的比赛分不出低赔方，不计入。赔率用的是库里现存的最新平均欧赔；11/28 至 12/2 的完赛比赛赔率曾被全量同步改写。
      </v-alert>
    </template>
  </div>
</template>
