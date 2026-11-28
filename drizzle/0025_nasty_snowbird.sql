CREATE TABLE "stock_splits" (
	"id" uuid PRIMARY KEY DEFAULT gen_random_uuid() NOT NULL,
	"instrument_id" uuid NOT NULL,
	"vendor_event_id" text NOT NULL,
	"execution_date" date NOT NULL,
	"split_from" numeric(20, 8) NOT NULL,
	"split_to" numeric(20, 8) NOT NULL,
	"created_at" timestamp with time zone DEFAULT now() NOT NULL,
	CONSTRAINT "uq_split_instrument_vendor" UNIQUE("instrument_id","vendor_event_id")
);
--> statement-breakpoint
ALTER TABLE "stock_splits" ADD CONSTRAINT "stock_splits_instrument_id_instruments_id_fk" FOREIGN KEY ("instrument_id") REFERENCES "public"."instruments"("id") ON DELETE cascade ON UPDATE no action;--> statement-breakpoint
CREATE INDEX "ix_split_instrument_date" ON "stock_splits" USING btree ("instrument_id","execution_date");