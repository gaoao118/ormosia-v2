<template>
  <main class="workspace">
    <header>
      <img :src="user.avatar" alt="" />
      <div>
        <div class="eyebrow">ORMOSIA / 管理中心</div>
        <h1>{{ user.nickName || user.name }}</h1>
      </div>
      <router-link class="account" to="/user/profile">个人中心 →</router-link>
    </header>
    <section v-if="links.length">
      <h2>常用管理</h2>
      <div class="shortcuts">
        <router-link v-for="item in links" :key="item.path" :to="item.path">
          <svg-icon :icon-class="item.icon" />
          <div><strong>{{ item.title }}</strong><p>{{ item.detail }}</p></div>
          <span aria-hidden="true">→</span>
        </router-link>
      </div>
    </section>
    <el-empty v-else description="当前账号暂无管理权限" />
  </main>
</template>

<script setup lang="ts">
import { computed } from 'vue'
import { useRouter } from 'vue-router'
import useUserStore from '@/store/modules/user'
import { checkPermi } from '@/utils/permission'

const user = useUserStore()
const router = useRouter()
const shortcuts = [
  ['system/user', 'user', '后台用户', '管理管理员账号与所属部门'],
  ['system/role', 'peoples', '角色管理', '配置菜单与数据访问范围'],
  ['system/notice', 'message', '通知公告', '查看和维护后台通知'],
  ['system/config', 'edit', '参数设置', '维护系统运行参数'],
  ['monitor/online', 'online', '在线用户', '查看当前管理端会话'],
  ['monitor/job', 'job', '定时任务', '查看任务状态与执行记录']
]
const links = computed(() => shortcuts.flatMap(([module, icon, title, detail]) => {
  const path = '/' + module
  const permission = module.replace('/', ':') + ':list'
  if (!checkPermi([permission]) || !router.getRoutes().some(route => route.path === path)) return []
  return [{ path, icon, title, detail }]
}))
</script>

<style scoped>
.workspace { max-width: 1100px; margin: 0 auto; padding: clamp(20px, 4vw, 56px); color: var(--el-text-color-primary); }
header, .shortcuts a { display: flex; align-items: center; gap: 16px; }
header { padding-bottom: 32px; border-bottom: 1px solid var(--el-border-color-light); }
header img { width: 56px; height: 56px; border-radius: 50%; object-fit: cover; }
.eyebrow { font-size: 12px; letter-spacing: .1em; color: var(--el-text-color-regular); }
h1 { font-size: 23px; margin: 6px 0 0; overflow-wrap: anywhere; }
.account { margin-left: auto; flex-shrink: 0; font-size: 14px; color: var(--el-color-primary); }
h2 { font-size: 17px; margin: 32px 0 18px; }
.shortcuts { display: grid; gap: 16px; grid-template-columns: repeat(auto-fit,minmax(min(100%,260px),1fr)); }
.shortcuts a { border: 1px solid var(--el-border-color-light); border-radius: 10px; padding: 24px 18px; background: var(--el-bg-color); }
.shortcuts a:hover, .shortcuts a:focus-visible { border-color: var(--el-color-primary); }
.shortcuts svg { color: var(--el-color-primary); font-size: 21px; }
.shortcuts span { margin-left: auto; }
.shortcuts p { font-size: 13px; color: var(--el-text-color-regular); margin: 7px 0 0; line-height: 1.5; }
</style>
