import { Component, Input, OnChanges } from '@angular/core';
import { CommonModule } from '@angular/common';
import { HttpClient } from '@angular/common/http';
import { API_ENDPOINTS } from '../../../core/constants/app.constants';

interface ShopVisit {
  id: number;
  visitorName?: string;
  visitorPhone?: string;
  openedWebsite: boolean;
  visitedAt: string;
}

/**
 * Who opened a shop in the customer app, newest first, with totals.
 *
 * Admin screens pass a shopId. The shop owner's screen passes nothing: the server
 * then works out the shop from the login, so an owner only ever sees their own.
 */
@Component({
  selector: 'app-shop-visit-history',
  standalone: true,
  imports: [CommonModule],
  template: `
    <div class="visit-card">
      <div class="visit-head">
        <h3>Customer visits from the mobile app</h3>
        <button type="button" class="link" (click)="reload()" [disabled]="loading">Refresh</button>
      </div>

      <div class="visit-stats">
        <div><b>{{ stats.total }}</b><span>Total opens</span></div>
        <div><b>{{ stats.today }}</b><span>Today</span></div>
        <div><b>{{ stats.last7Days }}</b><span>Last 7 days</span></div>
        <div><b>{{ stats.uniqueVisitors }}</b><span>Different customers</span></div>
        <div><b>{{ stats.websiteOpens }}</b><span>Opened website</span></div>
      </div>

      <p class="note" *ngIf="error">{{ error }}</p>
      <p class="note" *ngIf="!error && !loading && visits.length === 0">
        No one has opened this shop in the app yet.
      </p>

      <div class="table-wrap" *ngIf="visits.length > 0">
        <table>
          <thead>
            <tr><th>Date &amp; time</th><th>Customer</th><th>Phone</th><th>Opened</th></tr>
          </thead>
          <tbody>
            <tr *ngFor="let v of visits">
              <td>{{ v.visitedAt | date:'dd MMM yyyy, h:mm a' }}</td>
              <td>{{ v.visitorName || 'Guest (not signed in)' }}</td>
              <td>{{ v.visitorPhone || '-' }}</td>
              <td>{{ v.openedWebsite ? 'Website' : 'Shop page' }}</td>
            </tr>
          </tbody>
        </table>
      </div>

      <button type="button" class="link more" *ngIf="hasMore" (click)="loadMore()" [disabled]="loading">
        {{ loading ? 'Loading...' : 'Show older visits' }}
      </button>
    </div>
  `,
  styles: [`
    .visit-card { background: #fff; border-radius: 8px; padding: 16px; margin: 20px 0; box-shadow: 0 1px 3px rgba(0,0,0,.12); }
    .visit-head { display: flex; justify-content: space-between; align-items: center; }
    .visit-head h3 { margin: 0; font-size: 16px; font-weight: 600; }
    .visit-stats { display: flex; flex-wrap: wrap; gap: 12px; margin: 14px 0; }
    .visit-stats div { flex: 1 1 110px; background: #f5f7f5; border-radius: 6px; padding: 10px 12px; }
    .visit-stats b { display: block; font-size: 20px; font-variant-numeric: tabular-nums; }
    .visit-stats span { font-size: 12px; color: #666; }
    .table-wrap { overflow-x: auto; }
    table { width: 100%; border-collapse: collapse; font-size: 13px; }
    th, td { text-align: left; padding: 8px 10px; border-bottom: 1px solid #eee; white-space: nowrap; }
    th { color: #666; font-weight: 600; }
    .note { color: #666; font-size: 13px; }
    .link { background: none; border: 0; color: #2e7d32; cursor: pointer; font-weight: 600; padding: 4px 0; }
    .link[disabled] { opacity: .5; cursor: default; }
    .more { margin-top: 10px; }
  `]
})
export class ShopVisitHistoryComponent implements OnChanges {
  /** Admin: the shop to show. Left empty on the shop owner's own screen. */
  @Input() shopId?: number | null;
  /** True on the shop owner's screen, where there is no shopId to pass. */
  @Input() ownShop = false;

  stats = { total: 0, today: 0, last7Days: 0, uniqueVisitors: 0, websiteOpens: 0 };
  visits: ShopVisit[] = [];
  hasMore = false;
  loading = false;
  error = '';
  private page = 0;

  constructor(private http: HttpClient) {}

  ngOnChanges(): void {
    this.reload();
  }

  reload(): void {
    this.page = 0;
    this.visits = [];
    this.fetch();
  }

  loadMore(): void {
    this.page++;
    this.fetch();
  }

  private fetch(): void {
    if (!this.ownShop && !this.shopId) return;
    const base = API_ENDPOINTS.BASE_URL + API_ENDPOINTS.SHOPS.BASE;
    const url = this.ownShop ? `${base}/my-shop/visits` : `${base}/${this.shopId}/visits`;

    this.loading = true;
    this.error = '';
    this.http.get<any>(url, { params: { page: this.page, size: 50 } }).subscribe({
      next: (res) => {
        const data = res?.data || {};
        this.stats = {
          total: data.total || 0,
          today: data.today || 0,
          last7Days: data.last7Days || 0,
          uniqueVisitors: data.uniqueVisitors || 0,
          websiteOpens: data.websiteOpens || 0
        };
        this.visits = this.visits.concat(data.visits || []);
        this.hasMore = data.hasMore === true;
        this.loading = false;
      },
      error: () => {
        this.error = 'Could not load the visit history. Try Refresh.';
        this.loading = false;
      }
    });
  }
}
