import { Injectable } from '@angular/core';
import { HttpClient } from '@angular/common/http';
import { Observable } from 'rxjs';
import { map } from 'rxjs/operators';
import { environment } from '../../../../environments/environment';

/** PACK: price is for the whole pack. PLAN, DISH and ADDON: price is per guest. */
export type FoodItemKind = 'PACK' | 'PLAN' | 'DISH' | 'ADDON';

/** One menu line as the editor holds it and as the save API takes it. */
export interface FoodItemInput {
  id?: number | null;
  kind: FoodItemKind;
  name: string;
  nameTamil?: string | null;
  description?: string | null;
  /** PACK only: rice, mix, tiffin, sweet. */
  category?: string | null;
  /** PACK only: how many people one pack feeds. */
  serves?: number | null;
  price: number | null;
  emoji?: string | null;
  imageUrl?: string | null;
  /** What a mix pack or a function menu includes. */
  items?: string[];
  popular?: boolean;
  displayOrder?: number;
}

/** From `minGuests` guests, every guest costs `percentOff` percent less. */
export interface FoodPriceTier {
  minGuests: number | null;
  percentOff: number | null;
}

export interface SaveFoodMenuRequest {
  enabled: boolean;
  packNoticeHours: number;
  functionNoticeHours: number;
  minFunctionGuests: number;
  maxDaysAhead: number;
  items: FoodItemInput[];
  priceTiers: FoodPriceTier[];
}

/** The menu as the API returns it, grouped by kind. */
export interface FoodMenuResponse {
  enabled: boolean;
  packs: any[];
  plans: any[];
  dishes: any[];
  addOns: any[];
  priceTiers: FoodPriceTier[];
  packNoticeHours: number;
  functionNoticeHours: number;
  minFunctionGuests: number;
  maxDaysAhead: number;
}

export interface FoodOrderLine {
  kind: FoodItemKind;
  name: string;
  unitPrice: number;
  quantity: number;
  lineTotal: number;
}

export interface FoodOrder {
  id: number;
  reference: string;
  shopId: number;
  customerName?: string;
  customerPhone?: string;
  mode: 'PACK' | 'FUNCTION';
  guests?: number;
  eventType?: string;
  neededAt: string;
  deliveryType: 'HOME_DELIVERY' | 'SELF_PICKUP';
  address?: string;
  notes?: string;
  subtotal: number;
  percentOff: number;
  discount: number;
  total: number;
  status: 'REQUESTED' | 'CONFIRMED' | 'REJECTED' | 'CANCELLED' | 'COMPLETED';
  shopNote?: string;
  createdAt: string;
  lines: FoodOrderLine[];
}

/** Bulk food ordering for a shop: packs for a small group and per-guest function menus. */
@Injectable({ providedIn: 'root' })
export class FoodMenuService {
  private readonly menuUrl = `${environment.apiUrl}/food-menu`;
  private readonly ordersUrl = `${environment.apiUrl}/food-orders`;

  constructor(private http: HttpClient) {}

  getMenu(shopId: number): Observable<FoodMenuResponse> {
    return this.http.get<any>(`${this.menuUrl}/shop/${shopId}`).pipe(map(r => r.data));
  }

  /**
   * Saves the whole menu in one call. Lines left out are switched off for customers,
   * so what is sent is exactly what they will see.
   */
  saveMenu(shopId: number, body: SaveFoodMenuRequest): Observable<FoodMenuResponse> {
    return this.http.put<any>(`${this.menuUrl}/shop/${shopId}`, body).pipe(map(r => r.data));
  }

  getOrders(shopId: number): Observable<FoodOrder[]> {
    return this.http.get<any>(`${this.ordersUrl}/shop/${shopId}`).pipe(map(r => r.data || []));
  }

  updateStatus(orderId: number, status: FoodOrder['status'], shopNote?: string): Observable<FoodOrder> {
    return this.http
      .put<any>(`${this.ordersUrl}/${orderId}/status`, { status, shopNote: shopNote || null })
      .pipe(map(r => r.data));
  }
}
