import { performanceMonthQuerySchema, performanceMonthResponseSchema } from '@/lib/api/contracts';
import { jsonOk, parseQuery, unauthorized } from '@/lib/api/mobile/respond';
import { sessionUserId as userIdForSession } from '@/lib/api/mobile/session';
import { getPerformanceMonth } from '@/lib/performance/month';

export async function GET(request: Request) {
  const userId = await userIdForSession(request);
  if (!userId) return unauthorized();
  const query = parseQuery(request, performanceMonthQuerySchema);
  if (!query.ok) return query.response;
  return jsonOk(
    performanceMonthResponseSchema.parse(await getPerformanceMonth(userId, query.data.month)),
  );
}
