import {defineConfig} from '@playwright/test';export default defineConfig({testDir:'./test',testMatch:'electron.spec.mjs',timeout:90000,workers:1,reporter:'line'});
