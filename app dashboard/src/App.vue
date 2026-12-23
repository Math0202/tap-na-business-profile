<script setup>
import { RouterView } from 'vue-router'
</script>

<template>
  <header class="topbar">
    <a class="brand-mark" href="https://tapnam.com" aria-label="tap-na">
      <img src="/tap-na_logo.png" alt="tap-na" />
    </a>
  </header>
  <RouterView />
</template>
