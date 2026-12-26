import { Component, OnInit } from '@angular/core';
import { MatSnackBar } from '@angular/material/snack-bar';
import {
  FoodItemInput,
  FoodItemKind,
  FoodMenuResponse,
  FoodMenuService,
  FoodOrder,
  FoodPriceTier,
  SaveFoodMenuRequest,
} from '../../services/food-menu.service';

/** A menu line while it is being edited. `itemsText` is the included dishes, comma separated. */
interface EditRow extends FoodItemInput {
  itemsText: string;
}

interface Section {
  kind: FoodItemKind;
  title: string;
  hint: string;
  priceLabel: string;
  addLabel: string;
}

/**
 * Where a shop sets up bulk food ordering: ready packs ("Sambar Sadam, serves 10,
 * Rs 1000"), per-guest function menus, single dishes for a build-your-own menu, extras,
 * and the head-count discount. Also lists the food orders customers have placed.
 *
 * The whole menu is saved in one go: what is on this screen when Save is pressed is
 * exactly what customers see.
 */
@Component({
  selector: 'app-food-menu',
  templateUrl: './food-menu.component.html',
  styleUrls: ['./food-menu.component.scss'],
})
export class FoodMenuComponent implements OnInit {
  readonly sections: Section[] = [
    {
      kind: 'PACK',
      title: 'Food packs',
      hint: 'A ready pack at a fixed price. The price is for the whole pack.',
      priceLabel: 'Pack price (₹)',
      addLabel: 'Add pack',
    },
    {
      kind: 'PLAN',
      title: 'Function menus',
      hint: 'A full menu for a function. The price is for one guest.',
      priceLabel: 'Price per guest (₹)',
      addLabel: 'Add menu',
    },
    {
      kind: 'DISH',
      title: 'Single dishes',
      hint: 'Dishes a customer can pick one by one to make their own function menu. The price is for one guest.',
      priceLabel: 'Price per guest (₹)',
      addLabel: 'Add dish',
    },
    {
      kind: 'ADDON',
      title: 'Extras',
      hint: 'Optional extras on top of a function menu, such as ice cream or serving staff. The price is for one guest.',
      priceLabel: 'Price per guest (₹)',
      addLabel: 'Add extra',
    },
  ];

  readonly packCategories = [
    { value: 'rice', label: 'Rice' },
    { value: 'mix', label: 'Mix pack' },
    { value: 'tiffin', label: 'Tiffin' },
    { value: 'sweet', label: 'Sweet' },
  ];

  shopId: number | null = null;
  loading = false;
  saving = false;

  enabled = false;
  packNoticeHours = 6;
  functionNoticeHours = 72;
  minFunctionGuests = 50;
  maxDaysAhead = 60;

  rows: EditRow[] = [];
  tiers: FoodPriceTier[] = [];

  orders: FoodOrder[] = [];
  ordersLoading = false;
  /** Order id currently being updated, so its buttons can be disabled. */
  busyOrderId: number | null = null;
  /** What the shop wants to tell the customer, typed per order before answering. */
  notes: { [orderId: number]: string } = {};

  constructor(private foodMenuService: FoodMenuService, private snackBar: MatSnackBar) {}

  ngOnInit(): void {
    const stored = localStorage.getItem('current_shop_id');
    this.shopId = stored ? parseInt(stored, 10) : null;
    if (this.shopId) {
      this.load();
      this.loadOrders();
    }
  }

  // ------------------------------------------------------------------------- menu

  load(): void {
    if (!this.shopId) return;
    this.loading = true;
    this.foodMenuService.getMenu(this.shopId).subscribe({
      next: menu => {
        this.apply(menu);
        this.loading = false;
      },
      error: err => {
        this.loading = false;
        this.toast(err?.error?.message || 'Could not load the food menu');
      },
    });
  }

  private apply(menu: FoodMenuResponse): void {
    this.enabled = !!menu.enabled;
    this.packNoticeHours = menu.packNoticeHours;
    this.functionNoticeHours = menu.functionNoticeHours;
    this.minFunctionGuests = menu.minFunctionGuests;
    this.maxDaysAhead = menu.maxDaysAhead;
    this.tiers = (menu.priceTiers || []).map(t => ({ ...t }));

    // The API groups lines by kind and names the price differently for each; the
    // editor works on one flat list, so fold them back together here.
    this.rows = [
      ...(menu.packs || []).map(p => this.row('PACK', p, p.price, p.description)),
      ...(menu.plans || []).map(p => this.row('PLAN', p, p.pricePerHead, p.tagline)),
      ...(menu.dishes || []).map(d => this.row('DISH', d, d.pricePerHead, null)),
      ...(menu.addOns || []).map(a => this.row('ADDON', a, a.pricePerHead, null)),
    ];
  }

  private row(kind: FoodItemKind, src: any, price: number, description: string | null): EditRow {
    return {
      id: src.id ?? null,
      kind,
      name: src.name || '',
      nameTamil: src.nameTamil || '',
      description: description || '',
      category: src.category || (kind === 'PACK' ? 'rice' : null),
      serves: src.serves ?? (kind === 'PACK' ? 10 : null),
      price: price ?? null,
      emoji: src.emoji || '',
      imageUrl: src.imageUrl || '',
      popular: !!src.popular,
      itemsText: (src.items || []).join(', '),
    };
  }

  rowsOf(kind: FoodItemKind): EditRow[] {
    return this.rows.filter(r => r.kind === kind);
  }

  add(kind: FoodItemKind): void {
    this.rows.push(this.row(kind, {}, null as any, null));
  }

  remove(row: EditRow): void {
    this.rows = this.rows.filter(r => r !== row);
  }

  addTier(): void {
    this.tiers.push({ minGuests: null, percentOff: null });
  }

  removeTier(tier: FoodPriceTier): void {
    this.tiers = this.tiers.filter(t => t !== tier);
  }

  /** Price for one person, shown beside a pack so a wrong price is easy to spot. */
  perPerson(row: EditRow): number | null {
    if (!row.price || !row.serves) return null;
    return Math.round(row.price / row.serves);
  }

  /** The first thing wrong with the menu, in words the shop owner can act on. */
  private problem(): string | null {
    for (const r of this.rows) {
      const name = (r.name || '').trim();
      if (!name) return 'Every item needs a name. Fill it in or remove the empty row.';
      if (r.price === null || r.price === undefined || isNaN(+r.price) || +r.price < 0) {
        return `Enter a price for "${name}".`;
      }
      if (r.kind === 'PACK' && (!r.serves || r.serves < 1)) {
        return `Say how many people "${name}" serves.`;
      }
    }
    const seen = new Set<number>();
    for (const t of this.tiers) {
      if (!t.minGuests || t.minGuests < 1) return 'Each discount step needs a head count.';
      if (t.percentOff === null || t.percentOff === undefined || t.percentOff < 0 || t.percentOff > 90) {
        return 'A discount must be between 0 and 90 percent.';
      }
      if (seen.has(t.minGuests)) return `Two discount steps start at ${t.minGuests} guests.`;
      seen.add(t.minGuests);
    }
    if (this.enabled && !this.rows.some(r => r.kind === 'PACK' || r.kind === 'PLAN')) {
      return 'Add at least one food pack or function menu before switching food orders on.';
    }
    return null;
  }

  save(): void {
    if (!this.shopId || this.saving) return;
    const problem = this.problem();
    if (problem) {
      this.toast(problem);
      return;
    }

    const body: SaveFoodMenuRequest = {
      enabled: this.enabled,
      packNoticeHours: +this.packNoticeHours,
      functionNoticeHours: +this.functionNoticeHours,
      minFunctionGuests: +this.minFunctionGuests,
      maxDaysAhead: +this.maxDaysAhead,
      items: this.rows.map((r, i) => ({
        id: r.id ?? null,
        kind: r.kind,
        name: r.name.trim(),
        nameTamil: r.nameTamil || null,
        description: r.description || null,
        category: r.kind === 'PACK' ? r.category : null,
        serves: r.kind === 'PACK' ? +r.serves! : null,
        price: +r.price!,
        emoji: r.emoji || null,
        imageUrl: r.imageUrl || null,
        items: r.itemsText.split(',').map(s => s.trim()).filter(s => !!s),
        popular: r.kind === 'PLAN' ? !!r.popular : false,
        displayOrder: i + 1,
      })),
      priceTiers: this.tiers.map(t => ({ minGuests: +t.minGuests!, percentOff: +t.percentOff! })),
    };

    this.saving = true;
    this.foodMenuService.saveMenu(this.shopId, body).subscribe({
      next: menu => {
        this.apply(menu);
        this.saving = false;
        this.toast('Food menu saved');
      },
      error: err => {
        this.saving = false;
        this.toast(err?.error?.message || 'Could not save the food menu');
      },
    });
  }

  /**
   * Fills the editor from a menu file (the same JSON the save API takes). Nothing is
   * saved until Save is pressed, so a wrong file can simply be reloaded away.
   */
  importFile(event: Event): void {
    const input = event.target as HTMLInputElement;
    const file = input.files && input.files[0];
    input.value = '';
    if (!file) return;

    const reader = new FileReader();
    reader.onload = () => {
      try {
        const data = JSON.parse(String(reader.result));
        const items: any[] = Array.isArray(data.items) ? data.items : [];
        const kinds: FoodItemKind[] = ['PACK', 'PLAN', 'DISH', 'ADDON'];
        const imported = items
          .filter(i => kinds.includes(String(i.kind).toUpperCase() as FoodItemKind))
          // Ids in a file belong to whichever shop it came from; these are new lines here.
          .map(i => this.row(String(i.kind).toUpperCase() as FoodItemKind, { ...i, id: null }, i.price, i.description));
        if (!imported.length) {
          this.toast('That file has no menu items in it');
          return;
        }
        this.rows = [...this.rows, ...imported];
        if (Array.isArray(data.priceTiers) && !this.tiers.length) {
          this.tiers = data.priceTiers.map((t: any) => ({ minGuests: t.minGuests, percentOff: t.percentOff }));
        }
        this.toast(`${imported.length} items added. Check the prices, then press Save.`);
      } catch {
        this.toast('That file could not be read as a menu');
      }
    };
    reader.readAsText(file);
  }

  // ----------------------------------------------------------------------- orders

  loadOrders(): void {
    if (!this.shopId) return;
    this.ordersLoading = true;
    this.foodMenuService.getOrders(this.shopId).subscribe({
      next: orders => {
        this.orders = orders;
        this.ordersLoading = false;
      },
      error: () => {
        this.ordersLoading = false;
      },
    });
  }

  get waitingCount(): number {
    return this.orders.filter(o => o.status === 'REQUESTED').length;
  }

  setStatus(order: FoodOrder, status: FoodOrder['status']): void {
    if (this.busyOrderId) return;
    this.busyOrderId = order.id;
    this.foodMenuService.updateStatus(order.id, status, this.notes[order.id]).subscribe({
      next: updated => {
        this.orders = this.orders.map(o => (o.id === updated.id ? updated : o));
        this.busyOrderId = null;
        this.toast(`Order ${updated.reference} is now ${updated.status.toLowerCase()}`);
      },
      error: err => {
        this.busyOrderId = null;
        this.toast(err?.error?.message || 'Could not update the order');
      },
    });
  }

  private toast(message: string): void {
    this.snackBar.open(message, 'OK', { duration: 4000 });
  }
}
