<template>
  <section class="page">
    <header class="page-header"><div><h1>Kiểm duyệt nội dung</h1><p class="subtitle">Truyện, chương và bản chỉnh sửa đang chờ duyệt.</p></div><button class="button" :disabled="loading" @click="load">Tải lại</button></header>
    <div v-if="message" class="notice" :class="{ error: messageIsError }" role="status">{{ message }} <button v-if="messageIsError" class="link-button" @click="load">Thử lại</button></div>
    <div class="card">
      <div v-if="loading && !items.length" class="empty">Đang tải hàng chờ…</div>
      <div v-else-if="!items.length" class="empty">Hàng chờ kiểm duyệt đang trống.</div>
      <div v-else class="table-wrap"><table class="data-table"><thead><tr><th>Loại</th><th>Tiêu đề</th><th>Người gửi</th><th>Ngày gửi</th><th>Thao tác</th></tr></thead><tbody>
        <tr v-for="item in items" :key="`${item.targetType}-${item.id}`" :data-moderation-id="item.id"><td><span class="status pending">{{ typeLabel(item.targetType) }}</span></td><td><strong>{{ item.title }}</strong></td><td><code>{{ item.submittedBy }}</code></td><td>{{ formatDate(item.submittedAt) }}</td><td><button class="button primary" @click="showDetail(item)">Xem nội dung</button></td></tr>
      </tbody></table></div>
      <AdminPager :page="page" :page-size="pageSize" :total="total" :busy="loading" @change="changePage" />
    </div>

    <div v-if="selected" class="modal-backdrop" @click.self="closeDetail"><section class="modal wide moderation-modal" role="dialog" aria-modal="true" aria-labelledby="moderation-title">
      <div v-if="detailLoading" class="empty">Đang tải nội dung gửi duyệt…</div>
      <template v-else-if="comparison"><button class="button" @click="comparison=null">← Quay lại kết quả kiểm tra</button><h2>{{ comparison.title }}</h2><p>{{ comparison.novelTitle }} · Chương {{ comparison.chapterNumber }}</p><div v-if="comparisonLoading" class="empty">Đang tải nội dung đối chiếu…</div><div v-else-if="comparisonError" class="notice error">{{ comparisonError }} <button class="link-button" @click="openComparison(comparisonMatch)">Thử lại</button></div><div v-else class="content-preview comparison-content">{{ comparison.content }}</div></template>
      <template v-else-if="detail">
        <div class="detail-heading"><h2 id="moderation-title">{{ detail.title }}</h2><button class="icon-button" aria-label="Đóng" @click="closeDetail">×</button></div>
        <dl class="detail-grid"><dt>Loại</dt><dd>{{ typeLabel(detail.targetType) }}</dd><dt>Người gửi</dt><dd>{{ detail.submitterName }}</dd><dt>Thời điểm</dt><dd>{{ formatDate(detail.submittedAt) }}</dd><template v-if="detail.novelTitle"><dt>Truyện</dt><dd>{{ detail.novelTitle }}</dd></template><template v-if="detail.originalAuthor"><dt>Tác giả gốc</dt><dd>{{ detail.originalAuthor }}</dd></template><template v-if="detail.categoryNames"><dt>Thể loại</dt><dd>{{ detail.categoryNames }}</dd></template><template v-if="detail.description"><dt>Mô tả gửi duyệt</dt><dd>{{ detail.description }}</dd></template><template v-if="detail.chapterNumber != null"><dt>Số chương</dt><dd>{{ detail.chapterNumber }}</dd></template></dl>
        <div v-if="detail.content" class="content-preview">{{ detail.content }}</div>

        <section class="similarity-panel" aria-labelledby="similarity-heading">
          <div class="similarity-heading"><div><h3 id="similarity-heading">Kết quả kiểm tra tương đồng</h3><p class="subtitle">Điểm thể hiện mức tương đồng văn bản, dùng để hỗ trợ quản trị viên đánh giá.</p></div><button class="button primary" :disabled="similarityRunning" @click="runSimilarity">{{ similarityRunning ? 'Đang kiểm tra…' : 'Kiểm tra tương đồng' }}</button></div>
          <div v-if="similarityLoading" class="empty">Đang tải kết quả…</div>
          <div v-else-if="similarityError" class="notice error">{{ similarityError }} <button class="link-button" @click="loadSimilarity">Thử lại</button></div>
          <template v-else-if="similarity">
            <div class="similarity-summary"><span class="status" :class="similarityClass(similarity.state)">{{ similarity.stateLabel }}</span><strong v-if="similarity.overallPercent != null" class="similarity-score">{{ formatPercent(similarity.overallPercent) }}</strong><span v-if="!similarity.isCurrent" class="status rejected">Kết quả cũ</span></div>
            <p v-if="similarity.completedAt" class="subtitle">Kiểm tra lúc {{ formatDate(similarity.completedAt) }} · Phiên bản {{ similarity.targetType }}/{{ similarity.targetId }} · {{ similarity.algorithm }}</p>
            <p v-if="similarity.errorMessage" class="notice error">{{ similarity.errorMessage }}</p>
            <div v-if="similarity.matches?.length" class="similarity-matches"><article v-for="match in similarity.matches" :key="match.matchId" class="similarity-match"><div><strong>{{ match.matchedNovelTitle }} — Chương {{ match.matchedChapterNumber }}: {{ match.matchedChapterTitle }}</strong><p>Nguồn kiểm tra: {{ match.sourceChapterTitle }}</p><blockquote v-if="match.sourceExcerpt">“…{{ match.sourceExcerpt }}…”</blockquote></div><div class="match-actions"><strong>{{ formatPercent(match.similarityPercent) }}</strong><button class="button" @click="openComparison(match)">Mở nội dung đối chiếu</button></div></article></div>
          </template>
        </section>

        <div class="actions" style="margin-top:18px"><button class="button" @click="closeDetail">Đóng</button><button class="button primary" @click="openDecision(true)">Duyệt</button><button class="button danger" @click="openDecision(false)">Từ chối</button></div>
      </template>
      <template v-else><div class="notice error">{{ detailError }}</div><button class="button" @click="closeDetail">Đóng</button></template>
    </section></div>
    <DecisionDialog v-if="decision" :approve="decision.approve" :item-title="detail?.title || selected.title" :busy="submitting" :error="decisionError" @close="closeDecision" @confirm="submitDecision" />
  </section>
</template>

<script setup>
import { onMounted, ref } from 'vue'
import { useRoute } from 'vue-router'
import { administrationApi, publishingAdminApi } from '../api/adminApi'
import { apiMessage } from '../services/apiError'
import AdminPager from '../components/AdminPager.vue'
import DecisionDialog from '../components/DecisionDialog.vue'

const route=useRoute(),items=ref([]),page=ref(1),pageSize=10,total=ref(0),loading=ref(false),message=ref(''),messageIsError=ref(false)
const selected=ref(null),detail=ref(null),detailLoading=ref(false),detailError=ref(''),decision=ref(null),submitting=ref(false),decisionError=ref('')
const similarity=ref(null),similarityLoading=ref(false),similarityRunning=ref(false),similarityError=ref('')
const comparison=ref(null),comparisonMatch=ref(null),comparisonLoading=ref(false),comparisonError=ref('')

async function load(){loading.value=true;message.value='';try{const{data}=await publishingAdminApi.moderationQueue(page.value,pageSize);items.value=data.items||[];total.value=data.totalItems||0;if(!items.value.length&&page.value>1){page.value--;await load()}}catch(e){message.value=apiMessage(e,'Không tải được hàng chờ.');messageIsError.value=true}finally{loading.value=false}}
function changePage(value){page.value=value;load()}
async function showDetail(item){selected.value=item;detail.value=null;detailError.value='';detailLoading.value=true;similarity.value=null;comparison.value=null;try{detail.value=(await publishingAdminApi.moderationDetail(item.targetType,item.id)).data;await loadSimilarity()}catch(e){detailError.value=apiMessage(e,'Không tải được nội dung gửi duyệt.')}finally{detailLoading.value=false}}
async function loadSimilarity(){if(!selected.value)return;similarityLoading.value=true;similarityError.value='';try{similarity.value=(await publishingAdminApi.similarityResult(selected.value.targetType,selected.value.id)).data}catch(e){similarityError.value=apiMessage(e,'Không tải được kết quả kiểm tra.')}finally{similarityLoading.value=false}}
async function runSimilarity(){if(similarityRunning.value)return;similarityRunning.value=true;similarityError.value='';try{similarity.value=(await publishingAdminApi.runSimilarity(selected.value.targetType,selected.value.id)).data;message.value='Đã hoàn tất kiểm tra tương đồng.';messageIsError.value=false}catch(e){similarityError.value=apiMessage(e,'Kiểm tra tương đồng thất bại.')}finally{similarityRunning.value=false}}
async function openComparison(match){comparisonMatch.value=match;comparison.value={title:match.matchedChapterTitle,novelTitle:match.matchedNovelTitle,chapterNumber:match.matchedChapterNumber,content:''};comparisonLoading.value=true;comparisonError.value='';try{const{data}=await administrationApi.novelChapter(match.matchedNovelId,match.matchedChapterId);comparison.value={...comparison.value,...data,novelTitle:match.matchedNovelTitle}}catch(e){comparisonError.value=apiMessage(e,'Không tải được nội dung đối chiếu.')}finally{comparisonLoading.value=false}}
function closeDetail(){if(!submitting.value&&!similarityRunning.value){selected.value=null;detail.value=null;comparison.value=null}}
function openDecision(approve){decision.value={approve};decisionError.value=''}
function closeDecision(){if(!submitting.value)decision.value=null}
async function submitDecision(reason){if(submitting.value)return;submitting.value=true;decisionError.value='';try{await publishingAdminApi.decideModeration(selected.value.targetType,selected.value.id,decision.value.approve,reason||null);decision.value=null;selected.value=null;detail.value=null;await load();message.value='Đã xử lý nội dung và cập nhật hàng chờ.';messageIsError.value=false}catch(e){if(e.response?.status===409){decision.value=null;selected.value=null;detail.value=null;await load();message.value='Nội dung đã được quản trị viên khác xử lý. Danh sách đã được cập nhật.';messageIsError.value=false}else decisionError.value=apiMessage(e,'Không xử lý được nội dung.')}finally{submitting.value=false}}
const labels={novel:'Truyện mới',chapter:'Chương mới',novelRevision:'Bản sửa truyện',chapterRevision:'Bản sửa chương','novel-revision':'Bản sửa truyện','chapter-revision':'Bản sửa chương'}
const typeLabel=value=>labels[value]||value
const formatDate=value=>new Intl.DateTimeFormat('vi-VN',{dateStyle:'short',timeStyle:'short'}).format(new Date(value))
const formatPercent=value=>`${Number(value).toLocaleString('vi-VN',{maximumFractionDigits:2})}%`
const similarityClass=state=>state==='matches'?'rejected':state==='failed'?'rejected':state==='noMatch'?'approved':'pending'
onMounted(async()=>{await load();if(route.query.type&&route.query.id)await showDetail({targetType:String(route.query.type),id:String(route.query.id),title:'Nội dung gửi duyệt'})})
</script>

<style scoped>
.moderation-modal{max-height:90vh;overflow-y:auto}.similarity-panel{margin-top:1.5rem;padding-top:1.25rem;border-top:1px solid var(--border)}.similarity-heading{display:flex;align-items:flex-start;justify-content:space-between;gap:1rem}.similarity-heading h3{margin:0}.similarity-summary{display:flex;align-items:center;gap:.75rem;flex-wrap:wrap;margin:.9rem 0}.similarity-score{font-size:1.5rem;color:var(--primary)}.similarity-matches{display:grid;gap:.75rem}.similarity-match{display:flex;justify-content:space-between;gap:1rem;padding:1rem;border-radius:12px;background:var(--surface-soft,rgba(127,127,127,.08))}.similarity-match p{margin:.3rem 0}.similarity-match blockquote{margin:.5rem 0 0;padding-left:.75rem;border-left:3px solid var(--primary);white-space:pre-wrap}.match-actions{display:flex;flex-direction:column;align-items:flex-end;gap:.5rem;min-width:9rem}.comparison-content{white-space:pre-wrap;line-height:1.8;max-height:60vh;overflow:auto}@media(max-width:700px){.similarity-heading,.similarity-match{flex-direction:column}.match-actions{align-items:flex-start;min-width:0}}
</style>
