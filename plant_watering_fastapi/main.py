from datetime import datetime
from fastapi import FastAPI, Depends, HTTPException, UploadFile, File, Form
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel
from sqlalchemy import create_engine, Column, Integer, String, Boolean, ForeignKey
from sqlalchemy.ext.declarative import declarative_base
from sqlalchemy.orm import sessionmaker, Session, relationship
import os
from datetime import date
from pydantic import BaseModel

DATABASE_URL = "sqlite:///./garden.db"
engine = create_engine(DATABASE_URL, connect_args={"check_same_thread": False})
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
Base = declarative_base()

# Ensure a directory exists locally on your computer to save the images
UPLOAD_DIR = "uploaded_plants"
os.makedirs(UPLOAD_DIR, exist_ok=True)

class DBPlant(Base):
    __tablename__ = "plants"
    id = Column(Integer, primary_key=True, index=True)
    name = Column(String, index=True)
    type = Column(String)
    image_path = Column(String, nullable=True) # New column to save file paths!
    chores = relationship("DBChore", back_populates="plant", cascade="all, delete-orphan")

class DBChore(Base):
    __tablename__ = "chores"
    id = Column(Integer, primary_key=True, index=True)
    task = Column(String, index=True)
    is_completed = Column(Boolean, default=False)
    frequency_days = Column(Integer)
    completed_date = Column(String, nullable=True)
    plant_id = Column(Integer, ForeignKey("plants.id"))
    plant = relationship("DBPlant", back_populates="chores")

Base.metadata.create_all(bind=engine)

app = FastAPI(title="Smart Garden Tracker with Photos")

# This allows your Flutter app to load images over the internet using a URL
app.mount("/images", StaticFiles(directory=UPLOAD_DIR), name="images")

def get_db():
    db = SessionLocal()
    try: yield db
    finally: db.close()

# We changed this endpoint! Instead of JSON (BaseModel), it uses Form and File
@app.post("/plants/")
async def create_plant(
    name: str = Form(...),
    type: str = Form(...),
    image: UploadFile = File(...),
    db: Session = Depends(get_db)
):
    # 1. Save the binary image file safely onto your laptop's hard drive
    file_location = os.path.join(UPLOAD_DIR, image.filename)
    with open(file_location, "wb+") as file_object:
        file_object.write(image.file.read())

    # 2. Save the details to SQLite database
    new_plant = DBPlant(name=name, type=type, image_path=f"images/{image.filename}")
    db.add(new_plant)
    db.commit()
    db.refresh(new_plant)
    
    # 3. Generate automated chores
    plant_type = type.lower()
    water_days = 14 if "succulent" in plant_type else (2 if "fern" in plant_type else 4)
    
    chore1 = DBChore(task=f"Water {name}", frequency_days=water_days, plant_id=new_plant.id)
    db.add(chore1)
    db.commit()
    
    return {"message": "Plant and chores created successfully!"}

@app.get("/plants/")
def get_all_plants(db: Session = Depends(get_db)):
    plants = db.query(DBPlant).all()
    return [{
        "id": p.id, "name": p.name, "type": p.type, 
        "image_url": f"http://192.168.0.13:8000/{p.image_path}" if p.image_path else None,
        # INCLUDE COMPLETED_DATE IN THE NESTED CHORES DICT
        "chores": [{"id": c.id, "task": c.task, "is_completed": c.is_completed, "frequency_days": c.frequency_days, "completed_date": c.completed_date} for c in p.chores]
    } for p in plants]

@app.get("/chores/")
def get_all_chores(db: Session = Depends(get_db)):
    chores = db.query(DBChore).all()
    # MAP THE COMPLETED DATE VALUE SO FLUTTER SEES IT
    return [{
        "id": c.id, "task": c.task, "is_completed": c.is_completed, 
        "frequency_days": c.frequency_days, "completed_date": c.completed_date, "plant_id": c.plant_id
    } for c in chores]

@app.put("/chores/{chore_id}/complete")
def complete_chore(chore_id: int, db: Session = Depends(get_db)):
    db_chore = db.query(DBChore).filter(DBChore.id == chore_id).first()
    if not db_chore: 
        raise HTTPException(status_code=404, detail="Chore not found")
    
    db_chore.is_completed = True
    # AUTO-STAMP THE DATE ON THE BACKEND (e.g., "2026-06-30")
    db_chore.completed_date = datetime.now().strftime("%Y-%m-%d") 
    
    db.commit()
    return {"status": "success"}

@app.delete("/plants/{plant_id}/")
def delete_plant(plant_id: int, db: Session = Depends(get_db)):
    # 1. Search for the plant
    db_plant = db.query(DBPlant).filter(DBPlant.id == plant_id).first()
    
    # 2. If it's missing, tell the phone it's not found
    if not db_plant:
        raise HTTPException(status_code=404, detail="Plant not found")
        
    # 3. Delete the plant (SQLAlchemy will automatically delete its chores!)
    db.delete(db_plant)
    db.commit()
    
    return {"message": "Plant and associated chores deleted successfully"}

class ChoreResponse(BaseModel):
    id: int
    title: str
    next_watering: date # This will automatically output as "2026-07-16" in the JSON

    class Config:
        from_attributes = True