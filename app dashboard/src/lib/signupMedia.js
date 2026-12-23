import { api } from './api'

export function previewUrl(file) {
  return file ? URL.createObjectURL(file) : ''
}

export async function applySignupMedia({ avatarFile, bannerFile, form }) {
  const patch = {
    website: String(form.website || '').trim(),
    address: String(form.address || '').trim(),
    linkedin: String(form.linkedin || '').trim(),
    instagram: String(form.instagram || '').trim(),
    facebook: String(form.facebook || '').trim(),
    x: String(form.x || '').trim(),
    youtube: String(form.youtube || '').trim(),
    tiktok: String(form.tiktok || '').trim()
  }
  if (avatarFile) patch.avatar = await api.upload(avatarFile, 'avatar')
  if (bannerFile) patch.banner = await api.upload(bannerFile, 'banner')
  await api.updateMe(patch)
  return {
    avatar: patch.avatar || '',
    banner: patch.banner || ''
  }
}

export async function maybeEnrichSignup({ avatar, banner, country }) {
  if (avatar && banner) return { photo: '', logo: '', banner: '' }
  return api.enrichProfile({
    needPhoto: !avatar,
    needBanner: !banner,
    country: country || 'NA'
  })
}
