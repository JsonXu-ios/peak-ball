import { createRouter, createWebHistory, type RouteRecordRaw } from 'vue-router'
import { useAuthStore } from '@/store/auth'

const routes: RouteRecordRaw[] = [
  {
    path: '/login',
    name: 'Login',
    component: () => import('@/views/LoginView.vue'),
    meta: { requiresAuth: false },
  },
  {
    path: '/',
    component: () => import('@/layouts/AdminLayout.vue'),
    meta: { requiresAuth: true },
    redirect: '/dashboard',
    children: [
      {
        path: 'dashboard',
        name: 'Dashboard',
        component: () => import('@/views/dashboard/DashboardView.vue'),
        meta: { title: '仪表盘', icon: 'mdi-view-dashboard' },
      },
      // System Management
      {
        path: 'system/users',
        name: 'UserManage',
        component: () => import('@/views/system/UserManage.vue'),
        meta: { title: '用户管理', icon: 'mdi-account-multiple' },
      },
      {
        path: 'system/roles',
        name: 'RoleManage',
        component: () => import('@/views/system/RoleManage.vue'),
        meta: { title: '角色管理', icon: 'mdi-shield-account' },
      },
      {
        path: 'system/menus',
        name: 'MenuManage',
        component: () => import('@/views/system/MenuManage.vue'),
        meta: { title: '菜单管理', icon: 'mdi-menu' },
      },
      {
        path: 'system/permissions',
        name: 'PermissionManage',
        component: () => import('@/views/system/PermissionManage.vue'),
        meta: { title: '权限管理', icon: 'mdi-key' },
      },
      {
        path: 'system/logs',
        name: 'OperationLog',
        component: () => import('@/views/system/OperationLog.vue'),
        meta: { title: '操作日志', icon: 'mdi-history' },
      },
      // Crawler Management
      {
        path: 'public-sources/tasks',
        name: 'PublicSourceTasks',
        component: () => import('@/views/publicSources/PublicSources.vue'),
        meta: { title: '备选源采集任务', icon: 'mdi-database-sync' },
      },
      {
        path: 'public-sources/matches',
        name: 'PublicSourceMatches',
        component: () => import('@/views/publicSources/PublicSources.vue'),
        meta: { title: '备选源比赛分析', icon: 'mdi-soccer-field' },
      },
      {
        path: 'crawler/tasks',
        name: 'CrawlerTask',
        component: () => import('@/views/crawler/CrawlerTask.vue'),
        meta: { title: '爬虫任务', icon: 'mdi-robot' },
      },
      {
        path: 'crawler/logs',
        name: 'CrawlerLog',
        component: () => import('@/views/crawler/CrawlerLog.vue'),
        meta: { title: '爬虫日志', icon: 'mdi-text-box-outline' },
      },
      {
        path: 'crawler/sync',
        name: 'CrawlerSync',
        component: () => import('@/views/crawler/CrawlerSync.vue'),
        meta: { title: '数据同步', icon: 'mdi-sync' },
      },
      // Data Management
      {
        path: 'data/matches',
        name: 'MatchData',
        component: () => import('@/views/data/MatchData.vue'),
        meta: { title: '比赛数据', icon: 'mdi-soccer' },
      },
      {
        path: 'statistics/matches',
        name: 'MatchStatistics',
        component: () => import('@/views/statistics/MatchStatistics.vue'),
        meta: { title: '统计分析', icon: 'mdi-chart-box-outline' },
      },
      {
        path: 'statistics/draw',
        name: 'DrawAnalysis',
        component: () => import('@/views/statistics/DrawAnalysis.vue'),
        meta: { title: '平局模型验证', icon: 'mdi-scale-balance' },
      },
      {
        path: 'statistics/draw-history',
        name: 'DrawHistory',
        component: () => import('@/views/statistics/DrawHistory.vue'),
        meta: { title: '平局比赛观察', icon: 'mdi-soccer-field' },
      },
      {
        path: 'statistics/research-store',
        name: 'ResearchStore',
        component: () => import('@/views/statistics/ResearchStore.vue'),
        meta: { title: '研究与特征库', icon: 'mdi-database-search' },
      },
      {
        path: 'statistics/underking',
        name: 'UnderKing',
        component: () => import('@/views/statistics/UnderKing.vue'),
        meta: { title: '小球王', icon: 'mdi-crown' },
      },
      {
        path: 'statistics/cross',
        name: 'CrossStatistics',
        component: () => import('@/views/statistics/CrossStatistics.vue'),
        meta: { title: '信号命中率总台', icon: 'mdi-target' },
      },
      {
        path: 'statistics/lastdance',
        name: 'LastDance',
        component: () => import('@/views/statistics/LastDance.vue'),
        meta: { title: '最后一舞', icon: 'mdi-dance-ballroom' },
      },
      {
        path: 'statistics/finale',
        name: 'Finale',
        component: () => import('@/views/statistics/Finale.vue'),
        meta: { title: '终章', icon: 'mdi-flag-checkered' },
      },
      {
        path: 'statistics/trend',
        name: 'TrendBall',
        component: () => import('@/views/statistics/TrendBall.vue'),
        meta: { title: '趋势球', icon: 'mdi-chart-line' },
      },
      {
        path: 'statistics/fake',
        name: 'FakeDistribution',
        component: () => import('@/views/statistics/FakeDistribution.vue'),
        meta: { title: '假球分布', icon: 'mdi-drama-masks' },
      },
    ],
  },
  {
    path: '/:pathMatch(.*)*',
    redirect: '/dashboard',
  },
]

const router = createRouter({
  history: createWebHistory(),
  routes,
})

// Navigation guard
router.beforeEach(async (to, _from, next) => {
  const authStore = useAuthStore()

  if (to.meta.requiresAuth === false) {
    if (authStore.isLoggedIn && to.path === '/login') {
      next('/dashboard')
    } else {
      next()
    }
    return
  }

  if (!authStore.isLoggedIn) {
    next('/login')
    return
  }

  // Fetch user info if not loaded
  if (!authStore.user) {
    try {
      await authStore.fetchUserInfo()
    } catch {
      authStore.logout()
      next('/login')
      return
    }
  }

  next()
})

export default router
